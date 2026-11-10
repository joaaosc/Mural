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
    @State private var scrollPosition = ScrollPosition(idType: UUID.self)
    @State private var itemFrames: [UUID: CGRect] = [:]
    @State private var scrollMetrics = CanvasScrollMetrics(contentOffset: .zero, containerSize: .zero, contentSize: .zero)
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

        ScrollView {
            Group {
                if children.isEmpty {
                    emptyState
                } else {
                    ZStack(alignment: .topLeading) {
                        GalleryLayout {
                            ForEach(columnItems) { item in
                                measuredCard(for: item, columnItems: columnItems, selection: currentSelection)
                                    .galleryLane(item.kind.storesFile || item.kind == .link ? .media : .notes)
                                    .zIndex(stickyDrag?.id == item.id ? 1 : 0)
                            }
                        }
                        .zIndex(isDraggingFromColumns ? 1 : 0)
                        StickyPlacementLayout {
                            ForEach(placedStickies) { item in
                                let place = item.folderPosition ?? .zero
                                measuredCard(for: item, columnItems: columnItems, selection: currentSelection)
                                    .stickyPlacement(CGPoint(x: place.x, y: place.y))
                                    .zIndex(stickyDrag?.id == item.id ? 1 : 0)
                            }
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(Self.space))
                    } action: { _, area in
                        placementArea = area
                    }
                }
            }
            .padding(.leading, 104)
            .padding(.trailing, 64)
            .padding(.top, 70)
            .padding(.bottom, 90)
            // Shift + arrastar no vazio marca os cartões cruzados, medidos no mesmo espaço do conteúdo.
            .marqueeSelecting(in: Self.space, selection: currentSelection) { itemFrames }
            // O espaço de coordenadas pertence ao conteúdo, não ao viewport.
            .coordinateSpace(name: Self.space)
            .scrollTargetLayout()
        }
        .scrollPosition($scrollPosition)
        .discreetScrollIndicators()
        .canvasIndicatorInset()
        .onScrollGeometryChange(for: CanvasScrollMetrics.self) { geometry in
            CanvasScrollMetrics(geometry)
        } action: { _, metrics in
            scrollMetrics = metrics
            recordNewStickyPlace(metrics)
            confirmRestoreIfPossible()
        }
        // A área pode ser medida depois da primeira leitura da rolagem, e sem rolar não haveria outra.
        .onChange(of: placementArea) { recordNewStickyPlace(scrollMetrics) }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle else { return }
            captureReadingPosition()
        }
        .task(id: folder.id) { beginRestore() }
        .onChange(of: childIDs, initial: true) { _, ids in
            let liveIDs = Set(ids)
            itemFrames = itemFrames.filter { liveIDs.contains($0.key) }
            confirmRestoreIfPossible()
        }
        // A busca pede um cartão desta pasta. `initial: true` porque a pasta pode abrir depois do pedido; a chave só aparece depois
        // de restaurada a posição de leitura salva, que senão rolaria de volta por cima do cartão.
        .onChange(of: (presentationToken == nil || restoring) ? nil : tabs?.search?.pendingReveal, initial: true) { _, reveal in
            guard let reveal, reveal.boardID == session?.boardID, model.item(id: reveal.itemID)?.parentID == folder.id else { return }
            scrollPosition.scrollTo(id: reveal.itemID, anchor: .center)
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

    /// O cartão com o id de rolagem e a medição do quadro dele no espaço do conteúdo. O arrasto (`.offset`) vem antes
    /// da medição, então `itemFrames` guarda o quadro sem ele.
    private func measuredCard(
        for item: BoardItem, columnItems: [BoardItem], selection: CardSelection?
    ) -> some View {
        card(for: item, columnItems: columnItems, selection: selection)
            .id(item.id)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.space))
            } action: { _, frame in
                if frame.width > 0, frame.height > 0, frame.origin.x.isFinite, frame.origin.y.isFinite {
                    itemFrames[item.id] = frame
                } else {
                    itemFrames.removeValue(forKey: item.id)
                }
                confirmRestoreIfPossible()
            }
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
        if let firstID {
            scrollPosition.scrollTo(id: firstID, anchor: .top)
        } else {
            scrollPosition.scrollTo(y: fallbackY)
        }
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
