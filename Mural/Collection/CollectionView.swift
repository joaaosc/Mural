import MuralKit
import SwiftUI

/// Nível 2: o conteúdo de uma pasta, em colunas. Mídia numa faixa à esquerda, notas e listas
/// numa faixa mais estreita à direita, só com as colunas que os itens ocupam. Os post-its
/// podem ser arrastados: ficam soltos por cima das colunas, onde o ponteiro os largou, ou
/// entram na subpasta sobre a qual forem largados.
struct CollectionView: View {
    let folder: BoardItem
    let model: BoardModel
    let session: BoardWindowSession?
    let hero: HeroContext
    let filter: BoardFilter?
    var colorFilter: TagColor? = nil
    /// "Renomear…" no menu dos cartões desta pasta.
    var onRename: ((UUID) -> Void)? = nil
    /// "Adicionar/Editar legenda…" no menu dos cartões desta pasta.
    var onEditCaption: ((UUID) -> Void)? = nil
    /// "Adicionar/Editar etiquetas…" no menu dos cartões desta pasta.
    var onEditTags: ((UUID) -> Void)? = nil
    var onOpenItem: (UUID) -> Void

    /// Traz o pedido da busca para centralizar um cartão desta pasta; opcional porque as prévias não têm janela.
    @Environment(MuralTabs.self) private var tabs: MuralTabs?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
    @Environment(\.accessibilityEnabled) private var accessibilityEnabled
    @State private var scrollPosition = ScrollPosition(idType: UUID.self)
    /// Arranjo da página calculado dos dados (sem views), refeito só quando a pasta, o mural ou a largura mudam.
    @State private var geometryCache = FolderPageGeometryCache()
    /// Fora da Observação: gravar a rolagem a cada quadro num `@State` refaria a página inteira a cada quadro.
    @State private var scrollState = FolderScrollState()
    /// Faixa da página que fica montada; muda por degraus de meia tela (não por quadro de rolagem).
    @State private var band = FolderVisibleBand.initial
    @State private var pendingRestore: ReadingPosition?
    @State private var restoring = false
    @State private var presentationToken: ReadingPresentationToken?
    /// Post-it arrastado e quanto andou, em pontos do conteúdo.
    @State private var stickyDrag: StickyDrag?
    /// Área dos cartões (a das colunas e a dos post-its soltos), no espaço do conteúdo.
    @State private var placementArea: CGRect = .zero
    /// Volta sozinho a falso, inclusive quando o gesto é cancelado sem `onEnded`.
    @GestureState private var isDraggingSticky = false
    /// A espera de 120 ms antes do foco de luz da busca: cancelada por um pedido novo e quando a pasta sai da tela.
    @State private var lightUpTask: Task<Void, Never>?

    /// Nome do espaço de coordenadas em que os quadros e os arrastos são medidos. `nonisolated`: as medições
    /// (`onGeometryChange`) leem o nome fora do MainActor.
    private nonisolated static let space = "collection-content"
    /// Recuo de baixo da página (o de cima e o da esquerda moram em `FolderPageGeometry.contentOrigin`).
    private static let bottomPadding: CGFloat = 90

    private var scrollMetrics: CanvasScrollMetrics { scrollState.metrics }

    /// Quadro de cada cartão no espaço do conteúdo, tirado do arranjo (existe para todos, montados ou não).
    private var itemFrames: [UUID: CGRect] { geometryCache.latest?.contentFrameByID ?? [:] }

    /// Uma célula da página: o cartão e o quadro dele no arranjo; `isMounted` diz se leva o cartão completo ou só o lugar.
    private struct Slot: Identifiable {
        let index: Int
        let item: BoardItem
        let isMounted: Bool
        var id: UUID { item.id }
    }

    private struct PageSlots {
        var columns: [Slot]
        var stickies: [Slot]
    }

    /// As células de cada camada, em três modos de acessibilidade:
    /// - VoiceOver ou Controle por Botão ligados: tudo montado, como antes (a navegação por elemento precisa de todos).
    /// - Outro cliente de acessibilidade: o que está fora da faixa vira um lugar com o mesmo rótulo e o traço de botão.
    /// - Sem acessibilidade: o que está fora da faixa nem entra na árvore (a altura vem do arranjo, a barra de rolagem não muda).
    /// O post-it em arrasto fica sempre montado, mesmo que o ponteiro o leve para fora da faixa.
    private func pageSlots(geometry: FolderPageGeometry, columnItems: [BoardItem], placedStickies: [BoardItem]) -> PageSlots {
        let mode = CanvasAccessibilityMode(
            accessibilityEnabled: accessibilityEnabled, voiceOver: voiceOverEnabled, switchControl: switchControlEnabled)
        let range = band.mountedRange
        let dragged = stickyDrag?.id
        func slots(items: [BoardItem], visible: [Int]) -> [Slot] {
            var mounted = Set(visible)
            if mode == .everything {
                mounted = Set(items.indices)
            } else if let dragged, let index = items.firstIndex(where: { $0.id == dragged }) {
                mounted.insert(index)
            }
            if mode.keepsEveryItem {
                return items.indices.map { Slot(index: $0, item: items[$0], isMounted: mounted.contains($0)) }
            }
            return mounted.sorted().map { Slot(index: $0, item: items[$0], isMounted: true) }
        }
        return PageSlots(
            columns: slots(items: columnItems, visible: geometry.columnIndices(in: range)),
            stickies: slots(items: placedStickies, visible: geometry.stickyIndices(in: range)))
    }

    @ViewBuilder
    private func slotView(_ slot: Slot, columnItems: [BoardItem], selection: CardSelection?) -> some View {
        if slot.isMounted {
            card(for: slot.item, columnItems: columnItems, selection: selection)
        } else {
            // Só o lugar: sem conteúdo nem gestos, mas com o rótulo e o traço de botão do cartão para a acessibilidade.
            Color.clear
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(CardAccessibilityValue.label(for: slot.item))
                .accessibilityAddTraits(.isButton)
        }
    }

    /// Os testes (de interface e manuais) leem quantos cartões completos a página montou; fora deles o elemento nem existe.
    private static let exposesDiagnostics =
        LaunchConfiguration.isUITesting || ProcessInfo.processInfo.arguments.contains("-manualTesting")

    /// Elemento de 1 pt, sem clique, só para os testes: `mounted` são os cartões completos na árvore, `total` os da pasta, `last`
    /// o título do último cartão das colunas (`lastMounted`: se ele está montado), `mid` o do cartão no meio da faixa montada e `half` o
    /// do cartão de texto do meio da pasta (o teste abre um texto, sem vídeo).
    /// O estado vai no RÓTULO (o valor não chega ao XCUITest).
    private func diagnostics(columnItems: [BoardItem], geometry: FolderPageGeometry, slots: PageSlots?) -> some View {
        let mounted = (slots?.columns ?? []).count(where: \.isMounted) + (slots?.stickies ?? []).count(where: \.isMounted)
        let lastMounted = slots?.columns.last(where: \.isMounted)?.index == columnItems.count - 1
        let middle = geometry.columnIndices(in: band.centerY...band.centerY).first
        let mid = middle.map { columnItems[$0].title } ?? ""
        let texts = columnItems.filter { $0.kind == .text }
        let half = texts.isEmpty ? "" : texts[texts.count / 2].title
        return Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "mounted=\(mounted)|total=\(model.children(of: folder.id).count)|last=\(columnItems.last?.title ?? "")"
                    + "|lastMounted=\(lastMounted ? 1 : 0)|mid=\(mid)|half=\(half)"
            )
            .accessibilityIdentifier("folder-page-diagnostics")
    }

    /// Seletor de ⌘ só quando esta pasta é o nível de cima (sem um item aberto por cima dela).
    private var selection: CardSelection? {
        guard let session, session.path.last == .collection(folder.id) else { return nil }
        return CardSelection(session: session)
    }

    var body: some View {
        let children = model.children(of: folder.id)
        // Os cartões das colunas: tudo, menos os post-its largados num lugar livre da pasta.
        // Os post-its soltos são derivados da mesma lista já memoizada: não percorremos o board inteiro
        // nem fazemos uma segunda filtragem independente para descobrir os dois grupos.
        let split = splitChildren(children)
        let columnItems = split.columnItems
        let placedStickies = split.placedStickies
        let childIDs = split.childIDs
        let isDraggingFromColumns = stickyDrag?.isFromColumns == true
        let currentSelection = selection
        let geometry = geometryCache.geometry(
            folderID: folder.id, revision: model.boardRevision, width: placementArea.width
        ) {
            (
                columnItems.map { item in
                    FolderPageColumnItem(
                        id: item.id, lane: item.kind.storesFile || item.kind == .link ? .media : .notes,
                        aspectRatio: BoardLayout.aspectRatio(for: item))
                },
                placedStickies.map { item in
                    FolderPageSticky(id: item.id, position: CGPoint(x: item.folderPosition?.x ?? 0, y: item.folderPosition?.y ?? 0))
                }
            )
        }
        // Sem a largura medida ainda não há arranjo: a primeira medição da área traz a largura e refaz o corpo.
        let hasWidth = placementArea.width > 0
        let slots = hasWidth ? pageSlots(geometry: geometry, columnItems: columnItems, placedStickies: placedStickies) : nil

        ScrollView {
            Group {
                if children.isEmpty {
                    emptyState
                } else {
                    ZStack(alignment: .topLeading) {
                        PlacedFramesLayout(height: hasWidth ? geometry.columnsHeight : 0) {
                            ForEach(slots?.columns ?? []) { slot in
                                slotView(slot, columnItems: columnItems, selection: currentSelection)
                                    .placedFrame(geometry.columnFrames[slot.index])
                                    .zIndex(stickyDrag?.id == slot.item.id ? 1 : 0)
                            }
                        }
                        .zIndex(isDraggingFromColumns ? 1 : 0)
                        PlacedFramesLayout(height: hasWidth ? geometry.stickiesHeight : 0) {
                            ForEach(slots?.stickies ?? []) { slot in
                                slotView(slot, columnItems: columnItems, selection: currentSelection)
                                    .placedFrame(geometry.stickyFrames[slot.index])
                                    .zIndex(stickyDrag?.id == slot.item.id ? 1 : 0)
                            }
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if Self.exposesDiagnostics {
                            diagnostics(columnItems: columnItems, geometry: geometry, slots: slots)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(Self.space))
                    } action: { _, area in
                        placementArea = area
                    }
                }
            }
            .padding(.leading, FolderPageGeometry.contentOrigin.x)
            .padding(.trailing, 64)
            .padding(.top, FolderPageGeometry.contentOrigin.y)
            .padding(.bottom, Self.bottomPadding)
            // Shift + arrastar no vazio marca os cartões cruzados, medidos no mesmo espaço do conteúdo.
            .marqueeSelecting(in: Self.space, selection: currentSelection) { itemFrames }
            // O espaço de coordenadas pertence ao conteúdo, não ao viewport.
            .coordinateSpace(name: Self.space)
        }
        .scrollPosition($scrollPosition)
        .discreetScrollIndicators()
        .canvasIndicatorInset()
        .onScrollGeometryChange(for: CanvasScrollMetrics.self) { geometry in
            CanvasScrollMetrics(geometry)
        } action: { _, metrics in
            scrollState.metrics = metrics
            recordNewStickyPlace(metrics)
            confirmRestoreIfPossible()
        }
        .onScrollGeometryChange(for: FolderVisibleBand.self) { geometry in
            FolderVisibleBand(visibleRect: geometry.visibleRect, containerHeight: geometry.containerSize.height)
        } action: { _, newBand in
            band = newBand
        }
        // A área pode ser medida depois da primeira leitura da rolagem, e sem rolar não haveria outra.
        .onChange(of: placementArea) {
            recordNewStickyPlace(scrollMetrics)
            confirmRestoreIfPossible()
        }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle else { return }
            captureReadingPosition()
        }
        .task(id: folder.id) { beginRestore() }
        .onChange(of: childIDs, initial: true) { confirmRestoreIfPossible() }
        // A busca pede um cartão desta pasta. `initial: true` porque a pasta pode abrir depois do pedido; a chave só aparece depois
        // de restaurada a posição de leitura salva, que senão rolaria de volta por cima do cartão.
        .onChange(of: (presentationToken == nil || restoring) ? nil : tabs?.search?.pendingReveal, initial: true) { _, reveal in
            guard let reveal, reveal.boardID == session?.boardID, model.item(id: reveal.itemID)?.parentID == folder.id else { return }
            scrollToCenter(reveal.itemID)
            tabs?.search?.consumeReveal(reveal.id)
            lightUp(reveal.itemID)
        }
        // O foco de luz da busca (uma camada só, sem cliques e montada só enquanto toca) sobre a pasta aberta.
        .overlay { RevealSpotlightOverlay(spotlight: session?.spotlight, extendsUnderBars: false) }
        .onDisappear { lightUpTask?.cancel() }
        // Limpeza adiada do gesto inativo, cancelada se outro gesto começar ou a pasta sair da tela.
        .task(id: isDraggingSticky) {
            guard !isDraggingSticky else { return }
            await Task.yield()
            guard !Task.isCancelled, !isDraggingSticky else { return }
            stickyDrag = nil
        }
        .allowsHitTesting(!restoring)
        // O clique durante a restauração não cai no vazio: encerra a restauração onde ela estiver. Sem isto ele seria descartado até a
        // posição chegar ou o tempo (1,5 s) esgotar, e a pasta pareceria travada. Fica depois do `allowsHitTesting`, fora do bloqueio.
        .overlay {
            if restoring {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { endRestore() }
                    .accessibilityHidden(true)
            }
        }
        .readingRestoreTimeout(isRestoring: restoring) { endRestore() }
        .accessibilityHidden(restoring)
        .withoutNowPlayingObstacles()
    }

    /// Rola até o cartão ficar no meio da área visível. O quadro vem do arranjo (existe mesmo com o cartão fora da árvore) e o
    /// resultado é limitado como na restauração: do recuo de cima ao fim do conteúdo.
    private func scrollToCenter(_ id: UUID) {
        guard let frame = itemFrames[id] else { return }
        let metrics = scrollMetrics
        let minimum = -metrics.contentInsets.top
        let maximum = max(minimum, metrics.contentSize.height - metrics.containerSize.height + metrics.contentInsets.bottom)
        scrollPosition.scrollTo(y: min(max(minimum, frame.midY - metrics.visibleRect.height / 2), maximum))
    }

    /// O foco de luz no cartão que a busca trouxe. O `scrollTo(id:)` só vale no próximo layout, então espera a rolagem chegar antes
    /// de medir: o quadro do cartão (espaço do conteúdo) menos o canto da área inteira dá o lugar dele na tela. Sem quadro medido, ou
    /// com a pasta já fechada, não há foco.
    private func lightUp(_ id: UUID) {
        lightUpTask?.cancel()
        lightUpTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let frame = itemFrames[id], let session, session.path.last == .collection(folder.id) else { return }
            let area = scrollMetrics.visibleRect
            let onScreen = frame.offsetBy(dx: -area.minX, dy: -area.minY)
            guard onScreen.intersects(CGRect(origin: .zero, size: area.size)) else { return }
            session.spotlight.start(target: id, frame: onScreen, reduceMotion: reduceMotion)
        }
    }

    private func splitChildren(
        _ children: [BoardItem]
    ) -> (columnItems: [BoardItem], placedStickies: [BoardItem], childIDs: [UUID]) {
        var columnItems: [BoardItem] = []
        var placedStickies: [BoardItem] = []
        var childIDs: [UUID] = []
        columnItems.reserveCapacity(children.count)
        placedStickies.reserveCapacity(children.count)
        childIDs.reserveCapacity(children.count)
        for child in children {
            childIDs.append(child.id)
            if child.isPlacedInFolder {
                placedStickies.append(child)
            } else {
                columnItems.append(child)
            }
        }
        return (columnItems, placedStickies, childIDs)
    }

    private func card(for item: BoardItem, columnItems: [BoardItem], selection: CardSelection?) -> some View {
        CardButton(
            item: item,
            model: model,
            hero: hero.card(item.id),
            onOpen: { onOpenItem(item.id) },
            onDelete: session?.delete,
            onMoveToBoard: session?.moveToBoard,
            onMoveIntoFolder: session?.moveIntoFolder,
            onSetColorTag: { session?.setColorTag($1, for: $0) },
            onMoveUp: session?.moveUp,
            onRename: onRename,
            onEditCaption: onEditCaption,
            onEditTags: onEditTags,
            onToggleReminder: { id in Task { await session?.toggleReminder(id) } },
            onToggleMusic: { id in Task { await session?.toggleMusic(id) } },
            musicPhase: item.kind == .music ? session?.musicPhase(of: item.id) ?? .idle : .idle,
            selection: selection
        )
        .aspectRatio(BoardLayout.aspectRatio(for: item), contentMode: .fit)
        .cardEmphasis(
            BoardFilter.emphasis(for: item, kind: filter, color: colorFilter),
            usesShader: CardEmphasisEffect.usesShader(for: item.kind)
        )
        .dropTargetHighlight(stickyDrag?.tracker.target == item.id ? .armed : .none)
        .highPriorityGesture(stickyMoveGesture(for: item, columnItems: columnItems), isEnabled: item.kind == .sticky)
        .offset(stickyOffset(for: item))
    }

    /// Quanto o post-it arrastado já andou; os outros cartões ficam parados.
    private func stickyOffset(for item: BoardItem) -> CGSize {
        stickyDrag?.id == item.id ? stickyDrag?.translation ?? .zero : .zero
    }

    /// Arrasto de um post-it da pasta. O clique simples continua abrindo: o gesto só começa depois de 4 pontos de
    /// movimento e, por ter prioridade sobre o botão, impede que o arrasto abra o post-it. A posição só é gravada ao
    /// soltar, sem animação: o post-it fica onde o ponteiro o deixou, solto por cima das colunas e dos outros cartões.
    /// Soltar sobre uma subpasta (destacada antes de soltar) o guarda nela, desde que o domínio aceite o destino: ele
    /// sai desta pasta e perde o lugar solto. Os outros tipos de cartão não se movem.
    private func stickyMoveGesture(for item: BoardItem, columnItems: [BoardItem]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($isDraggingSticky) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                stickyDrag = drag(of: item, moved: value, columnItems: columnItems)
            }
            .onEnded { value in
                // Decide pelo ponto em que o botão foi solto: num arrasto rápido ele pode não ter chegado num
                // `onChanged`, e o destino anotado estaria atrasado.
                if let folderID = drag(of: item, moved: value, columnItems: columnItems).tracker.target {
                    store(item, in: folderID)
                    return
                }
                guard let frame = itemFrames[item.id], placementArea.width > 0 else {
                    stickyDrag = nil
                    return
                }
                // Canto do post-it onde o ponteiro o deixou, medido na área dos cartões.
                let origin = CGPoint(
                    x: frame.minX + value.translation.width - placementArea.minX,
                    y: frame.minY + value.translation.height - placementArea.minY)
                let place = StickyPlacement.position(forOrigin: origin, width: placementArea.width)
                let target = BoardPoint(x: place.x, y: place.y)
                // Sem animação: o post-it já está onde o ponteiro o deixou.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let session { session.placeInFolder(item.id, at: target) } else { model.placeInFolder(item.id, at: target) }
                    stickyDrag = nil
                }
            }
    }

    /// O arrasto de `item` com o ponteiro onde `value` o deixou. No primeiro movimento, anota as subpastas que podem
    /// guardar o post-it e a que já estava sob o ponteiro (ela só vira destino depois que o ponteiro sai dela uma
    /// vez); depois, só acompanha o ponteiro.
    private func drag(of item: BoardItem, moved value: DragGesture.Value, columnItems: [BoardItem]) -> StickyDrag {
        var current: StickyDrag
        if let existing = stickyDrag, existing.id == item.id {
            current = existing
        } else {
            let accepted = acceptedSubfolders(for: item, among: columnItems)
            current = StickyDrag(
                id: item.id,
                isFromColumns: columnItems.contains { $0.id == item.id },
                translation: .zero,
                tracker: FolderDropTracker(startFolder: subfolder(at: value.startLocation, among: accepted)),
                acceptedFolders: accepted)
        }
        current.translation = value.translation
        current.tracker.update(folderUnderPointer: subfolder(at: value.location, among: current.acceptedFolders))
        // Na coleção a pasta aceita o post-it na hora; o atraso de 1 s vale só no mural.
        current.tracker.armImmediately()
        return current
    }

    /// As subpastas desta pasta (as das colunas) que o domínio aceita como destino do post-it.
    private func acceptedSubfolders(for item: BoardItem, among columnItems: [BoardItem]) -> [UUID] {
        let accepted = Set(model.folderDestinations(for: item.id).map(\.id))
        return columnItems.filter { $0.kind == .folder && accepted.contains($0.id) }.map(\.id)
    }

    /// Subpasta sob um ponto do conteúdo, só entre as aceitas: soltar nunca é recusado em silêncio.
    private func subfolder(at point: CGPoint, among accepted: [UUID]) -> UUID? {
        StickyPlacement.folder(under: point, frames: itemFrames, among: accepted)
    }

    /// Guarda o post-it na subpasta: ele sai desta pasta e entra nas colunas da subpasta, sem animação.
    private func store(_ item: BoardItem, in folderID: UUID) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if let session {
                session.moveIntoFolder(item.id, folderID: folderID)
            } else {
                model.moveIntoFolder(item.id, folderID: folderID)
            }
            stickyDrag = nil
        }
    }

    /// O post-it novo nasce no meio do que está à vista, já na coordenada do lugar na pasta (a da área dos cartões).
    private func recordNewStickyPlace(_ metrics: CanvasScrollMetrics) {
        guard placementArea.width > 0 else { return }
        session?.recordCollectionVisibleCenter(
            folder.id, visibleRect: StickyPlacement.visibleRectForNewSticky(in: metrics, area: placementArea))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Pasta vazia", systemImage: "rectangle.stack")
        } description: {
            Text("Copie imagens, vídeos, PDFs, links ou texto e cole aqui com ⌘V, ou arraste para a janela.")
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }

    private func beginRestore() {
        guard let session else { return }
        let token = session.readingPresentationToken(for: folder.id)
        presentationToken = token
        pendingRestore = session.beginReadingRestore(token: token)
        guard case .collection(_, let firstID, _, let fallbackY) = pendingRestore else {
            restoring = false
            _ = session.finishReadingRestore(token: token)
            return
        }
        restoring = true
        // Com o cartão conhecido, `confirmRestoreIfPossible` rola até o quadro dele (vem do arranjo, não de medir views).
        if firstID == nil { scrollPosition.scrollTo(y: fallbackY) }
        confirmRestoreIfPossible()
    }

    /// Encerra a restauração da posição de leitura onde ela estiver, por clique ou por tempo esgotado: uma posição aproximada
    /// vale mais que uma pasta que não responde. Depois disso nenhuma rolagem pendente é refeita (`confirmRestoreIfPossible`).
    private func endRestore() {
        guard restoring else { return }
        restoring = false
        if let token = presentationToken { _ = session?.finishReadingRestore(token: token) }
    }

    private func confirmRestoreIfPossible() {
        guard restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token),
            case .collection = pendingRestore
        else { return }
        guard scrollMetrics.containerSize != .zero, scrollMetrics.contentSize != .zero else { return }
        // Só vale com o conteúdo já na altura do arranjo: antes disso o fim da rolagem é outro e a posição seria cortada.
        guard let geometry = geometryCache.latest, geometry.width > 0,
            scrollMetrics.contentSize.height + 1 >= FolderPageGeometry.contentOrigin.y + geometry.size.height + Self.bottomPadding
        else { return }
        guard
            let targetY = pendingRestore.flatMap({
                ReadingPosition.collectionTargetY(
                    $0,
                    itemFrame: $0.firstVisibleFrame(in: itemFrames),
                    contentHeight: scrollMetrics.contentSize.height,
                    viewportHeight: scrollMetrics.containerSize.height,
                    contentInsetsTop: scrollMetrics.contentInsets.top,
                    contentInsetsBottom: scrollMetrics.contentInsets.bottom)
            })
        else { return }
        if abs(scrollMetrics.visibleRect.minY - targetY) > 1 {
            scrollPosition.scrollTo(y: targetY)
            return
        }
        restoring = false
        _ = session.finishReadingRestore(token: token)
    }

    private func captureReadingPosition() {
        guard !restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token),
            session.restorationPhase == .ready
        else { return }
        let frames = itemFrames.map { (id: $0.key, frame: $0.value) }.sorted { $0.frame.minY < $1.frame.minY }
        let position = ReadingPosition.collectionSnapshot(
            folderID: folder.id,
            visibleRect: scrollMetrics.visibleRect,
            itemFrames: frames)
        session.recordReadingPosition(position, token: token)
    }
}

extension ReadingPosition {
    fileprivate var firstVisibleItemID: UUID? {
        guard case .collection(_, let id, _, _) = self else { return nil }
        return id
    }

    fileprivate func firstVisibleFrame(in frames: [UUID: CGRect]) -> CGRect? {
        guard let firstVisibleItemID else { return nil }
        return frames[firstVisibleItemID]
    }
}

/// Post-it em arrasto e quanto já andou desde que o gesto começou, em pontos do conteúdo.
private struct StickyDrag: Equatable {
    var id: UUID
    /// Fixa a camada de origem no início do gesto, evitando procurar o ID na galeria em cada recomposição.
    var isFromColumns: Bool
    var translation: CGSize
    /// Acompanha a subpasta que guardaria o post-it se ele fosse solto agora.
    var tracker: FolderDropTracker
    /// Subpastas desta pasta que o domínio aceita como destino, fixadas no começo do arrasto.
    var acceptedFolders: [UUID]
}
