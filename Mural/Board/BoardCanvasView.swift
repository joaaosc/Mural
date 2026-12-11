import AppKit
import MuralKit
import SwiftUI
import os

/// Nível 1: o mural livre, com rolagem nos dois sentidos e zoom.
struct BoardCanvasView: View {
    let model: BoardModel
    let hero: HeroContext
    let filter: BoardFilter?
    /// Destaque por cor da barra; some ao trocar de nível, como o filtro de tipo.
    var colorFilter: TagColor? = nil
    @Bindable var zoom: CanvasZoomController
    var onOpen: ([Destination]) -> Void
    var boardID: BoardID
    var generation: UInt64
    var onCanvasGeometryReady: (BoardID, UInt64, CanvasScrollMetrics) -> Void = { _, _, _ in }
    var onCanvasChange: (BoardID, UInt64, CanvasWorkspaceState) -> Void = { _, _, _ in }
    var onDelete: ((UUID) -> Void)? = nil
    var onMoveToBoard: ((UUID) -> Void)? = nil
    var onMoveIntoFolder: ((UUID, UUID) -> Void)? = nil
    var onSetColorTag: ((UUID, TagColor?) -> Void)? = nil
    var onToggleReminder: ((UUID) -> Void)? = nil
    var onToggleMusic: ((UUID) -> Void)? = nil
    var musicPhase: ((UUID) -> MusicCardPhase)? = nil
    var onMove: ((UUID, BoardPoint) -> Void)? = nil
    var onMoveGroup: (([UUID: BoardPoint], [UUID: BoardPoint]) -> Void)? = nil
    var onMoveGroupIntoFolder: (([UUID: BoardPoint], UUID) -> Void)? = nil
    /// Grava o tamanho de um post-it, arrastando o canto ou pelo menu (`nil` volta ao padrão). `nil` fala direto com o modelo,
    /// como `onMove`.
    var onResize: ((UUID, BoardSize?) -> Void)? = nil
    /// Grava posição e tamanho de uma vez, quando o arrasto é por um canto que não é o de baixo à direita (a posição muda junto).
    /// `nil` fala direto com o modelo.
    var onResizeFrame: ((UUID, BoardSize?, BoardPoint) -> Void)? = nil
    var onFreeTextEdit: ((UUID) -> Void)? = nil
    var onFreeTextMove: ((UUID, BoardPoint) -> Void)? = nil
    /// O mesmo de `onResize` para um texto livre.
    var onFreeTextResize: ((UUID, BoardSize?) -> Void)? = nil
    /// O mesmo de `onResizeFrame` para um texto livre.
    var onFreeTextResizeFrame: ((UUID, BoardSize?, BoardPoint) -> Void)? = nil
    var onFreeTextDelete: ((UUID) -> Void)? = nil
    /// "Renomear…" no menu de qualquer cartão.
    var onRename: ((UUID) -> Void)? = nil
    /// "Adicionar/Editar legenda…" no menu de qualquer cartão.
    var onEditCaption: ((UUID) -> Void)? = nil
    /// "Adicionar/Editar etiquetas…" no menu de qualquer cartão.
    var onEditTags: ((UUID) -> Void)? = nil
    /// Seletor de ⌘ dos cartões soltos; a prévia de pasta fica de fora.
    var selection: CardSelection? = nil
    /// Menu de contexto do fundo vazio do mural; `nil` sem permissão de edição.
    var backgroundMenu: BoardBackgroundMenu? = nil
    /// As ferramentas de desenho da janela; `nil` onde não se desenha (prévias, mural só para ver). Com uma ferramenta ativa, o
    /// ponteiro desenha ou apaga em vez de mexer nos cartões.
    var inkTools: InkToolbox? = nil
    /// Grava um traço novo, com desfazer; `nil` fala direto com o modelo, como `onMove`.
    var onAddStroke: ((InkStroke) -> Void)? = nil
    /// Apaga os traços de uma passada do apagador, com desfazer; `nil` fala direto com o modelo.
    var onRemoveStrokes: ((Set<UUID>) -> Void)? = nil
    /// Clique, menu e ferramenta das ligações entre cartões; `nil` deixa as ligações só desenhadas (prévias, nível coberto).
    var connectors: ConnectorActions? = nil
    var onDiagramUpdate: ((BoardDiagram, DiagramChange) -> Void)? = nil
    var onDiagramDelete: ((UUID) -> Void)? = nil
    var onDiagramDuplicate: ((BoardDiagram) -> Void)? = nil
    var selectedDiagramID: UUID? = nil
    var onDiagramSelect: ((UUID) -> Void)? = nil

    /// A pasta em foco, a pasta sob o ponteiro e a saída adiada da prévia. Fica fora do estado do mural: o corpo dele não lê a
    /// pasta em foco, então o ponteiro entrar e sair de uma pasta não refaz o mural inteiro.
    @State private var ownFolderFocus = FolderFocus()
    /// Os testes entregam o próprio foco pelo ambiente, para mudá-lo e contar as avaliações; fora deles vale o do mural.
    @Environment(FolderFocus.self) private var providedFolderFocus: FolderFocus?
    /// Última prévia de pasta calculada; só é refeita quando a pasta, os filhos, o zoom ou a região visível mudam.
    @State private var peekCache = FolderPeekCache()
    /// Cartão arrastado e quanto andou, em pontos do mural (sem zoom).
    @State private var drag: CardDrag?
    /// A folha de editar diagrama mora aqui, e não no diagrama, para não fechar com a edição quando ele some do mural.
    @State private var diagramEditing = DiagramEditing()
    /// Texto livre arrastado e quanto andou, em pontos do mural (sem zoom).
    @State private var freeTextDrag: FreeTextDrag?
    /// Post-it, foto ou texto livre com o ponteiro em cima: é quando a alça de redimensionar aparece. Fica fora do estado do mural,
    /// como a pasta em foco: só a alça lê o alvo, e o ponteiro passando pelos cartões não refaz o corpo do mural.
    @State private var ownResizableHover = ResizableHover()
    /// Os testes entregam o próprio alvo pelo ambiente, para mudá-lo e contar as avaliações do mural.
    @Environment(ResizableHover.self) private var providedResizableHover: ResizableHover?
    /// Redimensionamento em andamento e o tamanho que o arrasto do canto dá ao elemento agora, em pontos do mural.
    @State private var resizing: ResizeDrag?
    /// Cartão encolhendo em direção à pasta onde está sendo guardado; sai do mural no fim.
    @State private var storing: UUID?
    /// Retângulo de Shift + arrastar aberto: a prévia de pasta não aparece enquanto ele existe.
    @State private var isMarqueeActive = false
    /// O binding bidirecional do scroll pertence à identidade desta view. Mantê-lo
    /// fora do controlador observável impede um ciclo AttributeGraph → setter →
    /// nova avaliação durante restaurações programáticas.
    @State private var scrollPosition = ScrollPosition()
    /// Retângulo lógico com margem de pré-carregamento usado para não construir cartões fora da viewport.
    @State private var renderViewport = CGRect.zero
    /// Cache local que evita repetir o culling enquanto seus determinantes não mudam.
    @State private var cullingCache = CanvasRenderCulling.Cache()
    /// Os caminhos prontos dos traços de tinta e quais cruzam a região visível.
    @State private var inkCache = InkRenderCache()
    /// O traço em andamento e a passada do apagador, lidos só pelas camadas de tinta.
    @State private var inkState = InkCanvasState()
    /// As ligações com as pontas nos cartões soltos, refeitas só quando o mural muda: o arrasto só corta retângulos.
    @State private var connectorCache = ConnectorLayoutCache()
    /// Rolagem, arrasto, pinça e página por cima, para a luz de fundo do papel (`PaperLightLayer`) pausar; só ela lê estes valores.
    @State private var paperLight = PaperLightActivity()
    /// Volta sozinho a falso, inclusive quando o gesto é cancelado sem `onEnded`.
    @GestureState private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Os momentos curtos dos cartões (`CardMomentEffect`); ausente fora de um mural com sessão.
    @Environment(CardMoments.self) private var moments: CardMoments?
    /// O foco de luz da busca (`RevealSpotlightOverlay`); ausente fora de um mural com sessão.
    @Environment(RevealSpotlight.self) private var spotlight: RevealSpotlight?
    /// O brilho da ligação nova (`ConnectorGlintLayer`); ausente fora de um mural com sessão.
    @Environment(ConnectorGlint.self) private var connectorGlint: ConnectorGlint?
    @Environment(\.accessibilityEnabled) private var accessibilityEnabled
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled

    /// Folga em volta dos cartões, para o mural não terminar colado no último.
    private static let margin: CGFloat = 240
    /// Nome do espaço de coordenadas em que os arrastos são medidos.
    private static let space = "mural"
    /// Bordas da área útil, em pontos de tela, que a prévia de pasta evita: embaixo ficam a barra de criar cartões e o zoom. A barra
    /// da janela e a lista de murais, por baixo das quais o mural passa, já ficam fora da área útil.
    private static let peekScreenInsets = EdgeInsets(top: 12, leading: 12, bottom: 72, trailing: 12)

    /// O que está em destaque agora: cartão arrastado, pasta de destino e filtro. A pasta em foco fica de fora: quem precisa dela
    /// a lê de `folderFocus` (o véu, a prévia e a camada das pastas).
    private var focus: BoardFocus {
        BoardFocus(
            dragged: drag?.id, dropTarget: drag?.tracker?.target, filter: filter, colorFilter: colorFilter)
    }

    private var folderFocus: FolderFocus { providedFolderFocus ?? ownFolderFocus }
    private var resizableHover: ResizableHover { providedResizableHover ?? ownResizableHover }

    var body: some View {
        #if DEBUG
        let _ = folderFocus.noteEvaluation(\.canvas)
        #endif
        let items = model.rootItems
        let freeTexts = model.freeTexts
        // O culling, o desenho e a extensão usam os mesmos snapshots de tamanho quando a viewport
        // já foi medida. Isso também deixa `rootExtent` aproveitar os mapas sem materializá-los duas vezes.
        let itemSizes = displayedSizes(for: items, when: renderViewport)
        let freeTextSizes = displayedSizes(for: freeTexts, when: renderViewport)
        let itemSizeOverride = displayedSizeOverride(for: .item, when: renderViewport)
        let freeTextSizeOverride = displayedSizeOverride(for: .freeText, when: renderViewport)
        let extent = model.rootExtent
        let area = CanvasZoom.Area(extent: CGSize(width: extent.width, height: extent.height), margin: Self.margin, zoom: zoom.zoom)
        let currentFocus = focus
        let folderFocus = folderFocus
        // A pasta em foco e a pasta sob o ponteiro ficam sempre montadas (a saída do ponteiro precisa chegar a elas), lidas sem
        // observação: o corpo do mural não passa a depender do foco.
        let alwaysRendered = Set(
            [
                drag?.id, storing, folderFocus.folderIgnoringObservation, folderFocus.pointerFolder, drag?.tracker?.target,
                resizing?.target.itemID,
            ].compactMap { $0 }
        )
        .union(drag?.origins.keys.map { $0 } ?? [])
        let alwaysRenderedFreeTexts = Set(
            [
                freeTextDrag?.id,
                resizableHover.targetIgnoringObservation?.freeTextID,
                resizing?.target.freeTextID,
            ].compactMap { $0 })
        // A seleção por retângulo usa o mapa geométrico completo capturado no início
        // do gesto; os cartões fora da viewport não precisam entrar na árvore visual.
        let accessibilityMode = CanvasAccessibilityMode(
            accessibilityEnabled: accessibilityEnabled, voiceOver: voiceOverEnabled, switchControl: switchControlEnabled)
        let forceAll = accessibilityMode.keepsEveryItem
        let cullingKey = CanvasRenderCulling.Key(
            boardID: boardID,
            generation: generation,
            boardRevision: model.boardRevision,
            renderViewport: renderViewport,
            alwaysRendered: alwaysRendered,
            alwaysRenderedFreeTexts: alwaysRenderedFreeTexts,
            forceAll: forceAll,
            resizingItemID: resizing.flatMap { target in
                guard case .item(let id) = target.target else { return nil }
                return id
            },
            resizingFreeTextID: resizing?.target.freeTextID,
            resizingSize: resizing?.size)
        let rendered = cullingCache.content(
            for: cullingKey,
            items: items,
            freeTexts: freeTexts,
            diagrams: model.board.diagrams,
            viewport: renderViewport,
            alwaysRendered: alwaysRendered,
            alwaysRenderedFreeTexts: alwaysRenderedFreeTexts,
            forceAll: forceAll,
            itemSizes: itemSizes,
            freeTextSizes: freeTextSizes,
            itemSizeOverride: itemSizeOverride,
            freeTextSizeOverride: freeTextSizeOverride)
        // Os cartões apagados que ainda se desfazem (já fora do modelo) seguem na lista até o fim do efeito.
        let renderedItems = moments?.drawing(rendered.items, in: model) ?? rendered.items
        let renderedFreeTexts = rendered.freeTexts
        let inkMode = inkTools?.mode
        // A prévia de uma pasta só é calculada quando a pasta entra em foco, por quem a mostra (`FolderPeekHost`).
        let peek = { (folderID: UUID) in
            folderPeek(
                for: folderID, among: renderedItems, visualIDs: rendered.visualItemIDs, sizes: itemSizes, override: itemSizeOverride,
                freeTexts: renderedFreeTexts, freeTextSizes: freeTextSizes, freeTextOverride: freeTextSizeOverride)
        }
        let connectorLines = connectorLines(sizes: itemSizes, override: itemSizeOverride)

        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                // As ligações ficam por baixo de todos os cartões, inclusive das fotos (que descem a -1 e -2), com os mesmos quadros
                // deles: a seta acompanha o cartão arrastado ou redimensionado.
                ConnectorLayer(
                    lines: connectorLines, viewport: renderViewport, zoom: zoom.zoom, actions: connectors,
                    title: { model.item(id: $0).map(CardAccessibilityValue.name(for:)) ?? "" }
                )
                .zIndex(-10)
                // O brilho de uma ligação nova percorre a linha por cima dela e por baixo de todos os cartões.
                ConnectorGlintLayer(glint: connectorGlint, lines: connectorLines)
                    .zIndex(-9)
                // Um item só por posição da lista, inteiro ou leve (nunca os dois): a ordem dos itens na árvore de acessibilidade
                // fica a mesma de quando todos eram inteiros.
                ForEach(renderedItems) { item in
                    if rendered.isStandIn(item: item.id, mode: accessibilityMode), moments?.isDeparting(item.id) != true {
                        // Fora do recorte, com um cliente de acessibilidade que não é leitor de tela: só o rótulo, no lugar do cartão.
                        let size = displayedSize(for: item, cachedSizes: itemSizes, override: itemSizeOverride)
                        CanvasAccessibleStandIn(
                            label: CardAccessibilityValue.label(for: item), isButton: true,
                            frame: CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height), zoom: zoom
                        )
                        .zIndex(currentFocus.layer(for: item))
                    } else {
                        let itemEmphasis = currentFocus.emphasis(for: item)
                        let itemSize = displayedSize(for: item, cachedSizes: itemSizes, override: itemSizeOverride)
                        let shrink = hoverShrinkState(for: item, size: itemSize)
                        cardGroup(
                            for: item, size: itemSize, focus: currentFocus,
                            rendersContent: rendered.visualItemIDs.contains(item.id) || moments?.isDeparting(item.id) == true,
                            peek: peek
                        )
                        .modifier(
                            CardBoardAppearance(
                                kind: item.kind, emphasis: itemEmphasis, animatesEmphasis: hero.presented.isEmpty,
                                isShrunk: shrink.isShrunk, shrinkAnchor: shrink.anchor, shrinkMinScale: shrink.minScale,
                                size: CGSize(width: itemSize.width, height: itemSize.height), reduceMotion: reduceMotion,
                                isStoring: storing == item.id, storeAnchor: storeAnchor(for: item, size: itemSize),
                                offset: offset(for: item))
                        )
                        // A camada, com a subida acima do véu da pasta em foco, do arrastado e do destino, mora num modificador: só
                        // ele (e só nas pastas e no arrastado) lê a pasta em foco.
                        .modifier(
                            FolderFocusLayer(
                                focus: folderFocus, item: item, resting: currentFocus, emphasis: itemEmphasis,
                                isGroupDragged: drag?.origins[item.id] != nil))
                    }
                }
                // Só os diagramas na área desenhada (o mesmo recorte dos cartões), numa camada estável entre cartões e textos.
                ForEach(rendered.diagrams) { diagram in
                    DiagramCanvasItem(
                        item: diagram, coordinateSpace: Self.space, onUpdate: onDiagramUpdate, onDelete: onDiagramDelete,
                        onDuplicate: onDiagramDuplicate, onEdit: { diagramEditing.item = $0 },
                        isSelected: selectedDiagramID == diagram.id, onSelect: onDiagramSelect, zoom: CGFloat(zoom.zoom)
                    )
                    .offset(x: diagram.position.x, y: diagram.position.y)
                    .zIndex(BoardFocus.diagramLayer)
                }
                ForEach(renderedFreeTexts) { freeText in
                    let freeTextSize = displayedSize(for: freeText, cachedSizes: freeTextSizes, override: freeTextSizeOverride)
                    if rendered.isStandIn(freeText: freeText.id, mode: accessibilityMode) {
                        // O mesmo rótulo de `BoardFreeTextView`.
                        CanvasAccessibleStandIn(
                            label: BoardFreeTextView.accessibilityLabel(for: freeText), isButton: false,
                            frame: CGRect(
                                x: freeText.position.x, y: freeText.position.y, width: freeTextSize.width, height: freeTextSize.height),
                            zoom: zoom
                        )
                        .zIndex(BoardFocus.freeTextLayer)
                    } else {
                        BoardFreeTextView(
                            freeText: freeText,
                            size: freeTextSize,
                            rendersContent: rendered.visualFreeTextIDs.contains(freeText.id),
                            onEdit: { onFreeTextEdit?(freeText.id) },
                            onDelete: { onFreeTextDelete?(freeText.id) },
                            onNudge: { delta in nudgeFreeText(freeText.id, by: delta) },
                            onResize: { size in
                                withAnimation(reduceMotion ? nil : .smooth) { commitResize(.freeText(freeText.id), to: size) }
                            }
                        )
                        // A alça vem antes do gesto: o arrasto que começa nela chega ao gesto do texto, que decide pelo canto.
                        .modifier(resizeHandle(for: .freeText(freeText.id)))
                        .resizeCornerPointer(size: freeTextSize, zoom: zoom.zoom, isEnabled: allowsResizeCornerPointer)
                        .onHover { inside in resizableHoverChanged(.freeText(freeText.id), inside: inside) }
                        .offset(freeTextOffset(for: freeText))
                        // Com uma pasta em foco, o véu (logo acima) esmaece os textos livres junto com os cartões.
                        .zIndex(BoardFocus.freeTextLayer)
                        .highPriorityGesture(freeTextMoveGesture(for: freeText))
                    }
                }
                // Uma camada só esmaece o mural com uma pasta em foco; a pasta, o destino e o arrastado sobem acima dela
                // (`BoardFocus.layer`). Ela passa da área dos cartões uma janela inteira para cada lado: cobre por igual o fundo
                // à vista também num mural pequeno e na folga do fim da rolagem, sem uma borda de véu no meio da janela.
                FolderFocusVeil(focus: folderFocus, isCovered: !hero.presented.isEmpty)
                    .padding(-max(renderViewport.width, renderViewport.height))
                    .zIndex(BoardFocus.veilLayer)
            }
            // Com uma ferramenta de desenho ativa, nenhum cartão recebe clique, arrasto ou ponteiro: tudo é da camada de desenho.
            .allowsHitTesting(inkMode == nil)
            .frame(width: area.content.width, height: area.content.height, alignment: .topLeading)
            // A tinta fica por cima dos cartões e dos textos livres, em pontos do mural (o zoom do canvas a amplia junto).
            .overlay(alignment: .topLeading) {
                InkLayerView(model: model, viewport: renderViewport, zoom: zoom.zoom, cache: inkCache, state: inkState)
            }
            // A camada que recebe o desenho cobre também a folga à esquerda e acima da origem: dá para desenhar ali.
            .overlay(alignment: .topLeading) {
                if let inkMode, let inkTools {
                    // Ligar Cartões não desenha tinta: o arrasto vai de um cartão a outro, pelos quadros mostrados agora.
                    if inkMode == .connect {
                        ConnectorInputLayer(
                            targets: connectorTargets(of: items, sizes: itemSizes, override: itemSizeOverride),
                            slack: area.slack, contentSize: area.content, zoom: zoom.zoom, coordinateSpace: Self.space,
                            onConnect: { connectors?.connect($0, $1) })
                    } else {
                        inkInputLayer(mode: inkMode, tools: inkTools, area: area)
                    }
                }
            }
            // Os arrastos medem neste espaço, em pontos do mural, sem o zoom.
            .coordinateSpace(.named(Self.space))
            .padding(.leading, area.slack)
            .padding(.top, area.slack)
            // Shift + arrastar no vazio marca os cartões cruzados; o contorno fica com um ponto na tela.
            .marqueeSelecting(
                in: Self.space + ".background", selection: selection, lineWidth: 1 / zoom.zoom, isActive: $isMarqueeActive,
                onPan: { zoom.pan($0) }, backgroundMenu: backgroundMenu,
                // O clique no fundo vazio tira a marcação da ligação e a do diagrama (`selectConnector(nil)` cuida das duas).
                onBackgroundTap: connectors.map { actions in
                    { if actions.selectedID != nil || selectedDiagramID != nil { actions.select(nil) } }
                }
            ) {
                cardFrames(of: items, displayedSizes: itemSizes, sizeOverride: itemSizeOverride)
                    .mapValues { $0.offsetBy(dx: area.slack, dy: area.slack) }
            }
            .coordinateSpace(.named(Self.space + ".background"))
            .environment(\.canvasZoom, zoom.zoom)
            .scaleEffect(zoom.zoom, anchor: .topLeading)
            .frame(width: area.layout.width, height: area.layout.height, alignment: .topLeading)
            // Escala visual da pinça, ancorada no ponto entre os dedos.
            .modifier(LiveZoomEffect(zoom: zoom, layoutSize: area.layout))
        }
        .scrollPosition($scrollPosition)
        // O VoiceOver (e os testes) leem quantos traços de tinta o mural tem: a tinta não tem elementos próprios.
        .accessibilityIdentifier("board-canvas")
        .accessibilityValue(InkWording.strokeCount(model.board.ink.count))
        // Uma camada só por cima do mural: o foco de luz de quando a busca leva a um cartão (sem cliques, e montada só enquanto toca: em repouso ela tiraria o ponto de clique do mural).
        .overlay { RevealSpotlightOverlay(spotlight: spotlight) }
        // Na área segura, o sistema já recua as barras de rolagem para fora da barra da janela e da lista de murais.
        .discreetScrollIndicators([.horizontal, .vertical])
        // O fundo do mural passa por baixo da barra e da lista junto com os cartões.
        .background { SurfaceFill(.board).overlay { PaperLightLayer(activity: paperLight) }.ignoresSafeArea() }
        .onScrollGeometryChange(for: CanvasScrollMetrics.self) { geometry in
            CanvasScrollMetrics(geometry)
        } action: { _, metrics in
            zoom.apply(metrics)
            let logicalRect = metrics.visibleRect.offsetBy(dx: -zoom.canvasOrigin.x, dy: -zoom.canvasOrigin.y)
            let nextViewport = CanvasRenderCulling.logicalVisibleRect(logicalRect, zoom: zoom.zoom)
            if CanvasRenderCulling.shouldUpdateViewport(current: renderViewport, next: nextViewport) {
                renderViewport = nextViewport
            }
            onCanvasGeometryReady(boardID, generation, metrics)
        }
        .onScrollPhaseChange { _, phase in
            paperLight.isScrolling = phase != .idle
            guard phase == .idle else { return }
            onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
        }
        .onChange(of: CGSize(width: extent.width, height: extent.height), initial: true) { zoom.contentExtent = $1 }
        .onChange(of: model.boardRevision, initial: true) {
            zoom.contentGeometry = CanvasZoom.geometry(of: model)
            dropFocusOfMissingFolder()
        }
        // Sem tinta (o último traço apagado, "Limpar Desenhos…"), a camada de tinta some e não pede mais nada ao cache: os
        // caminhos guardados saem da memória aqui.
        .onChange(of: model.board.ink.isEmpty) { _, isEmpty in
            if isEmpty { inkCache.removeAll() }
        }
        .onChange(of: reduceMotion, initial: true) { zoom.reduceMotion = $1 }
        .modifier(SidebarViewportHold(zoom: zoom))
        .onChange(of: zoom.scrollRequest, initial: true) { _, request in
            guard let request else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                // O controlador pede o `contentOffset`; o `scrollTo(point:)` quer o canto da área útil, com os recuos de agora.
                scrollPosition.scrollTo(point: zoom.metrics.scrollToPoint(reaching: request.point))
            }
        }
        .onChange(of: zoom.zoom) { _, newZoom in
            // O controlador já publicou o retângulo compensado no mesmo commit do zoom.
            // Preservar o último recorte se ainda não houver geometria evita construir
            // todos os cartões por um quadro enquanto o ScrollView atualiza o layout.
            renderViewport = CanvasRenderCulling.viewportAfterZoom(
                current: renderViewport,
                visibleRect: zoom.visibleRect.offsetBy(dx: -zoom.canvasOrigin.x, dy: -zoom.canvasOrigin.y),
                zoom: newZoom)
        }
        // Limpeza adiada do gesto inativo. Um novo gesto ou a saída da view cancela esta tarefa,
        // para uma limpeza antiga não apagar o deslocamento ou tamanho do gesto seguinte.
        .task(id: isDragging) {
            guard !isDragging else { return }
            // Um gesto de texto livre também pode ser cancelado sem `onEnded`.
            // Limpar o deslocamento transitório evita deixar a anotação desenhada
            // numa posição que nunca foi persistida.
            await Task.yield()
            guard !Task.isCancelled, !isDragging else { return }
            freeTextDrag = nil
            // O tamanho ao vivo também não pode permanecer desenhado sem ter sido gravado.
            resizing = nil
            // Um cartão sendo guardado ainda precisa do arrasto até o fim da animação.
            guard drag != nil, storing == nil else { return }
            drag = nil
            folderFocus.show(folderFocus.pointerFolder)
        }
        .gesture(
            MagnifyGesture()
                .onChanged {
                    paperLight.isPinching = true
                    zoom.pinchChanged(magnification: $0.magnification, startLocation: $0.startLocation)
                }
                .onEnded {
                    paperLight.isPinching = false
                    zoom.pinchEnded(magnification: $0.magnification)
                }
        )
        // O menu Visualizar só age no mural quando ele está na frente.
        .focusedSceneValue(hero.presented.isEmpty ? zoom : nil)
        .onChange(of: hero.presented.isEmpty, initial: true) { _, isEmpty in
            zoom.isInteractive = isEmpty
            paperLight.isCovered = !isEmpty
        }
        .onChange(of: isDragging) { _, dragging in
            paperLight.isDragging = dragging
            if !dragging {
                if storing == nil { drag = nil }
                freeTextDrag = nil
                resizing = nil
            }
        }
        .onChange(of: isMarqueeActive) { _, active in
            guard active else { return }
            folderFocus.exitTask?.cancel()
            folderFocus.show(nil)
        }
        // A ferramenta de desenho fecha a prévia de pasta e a alça de redimensionar que o ponteiro tinha aberto.
        .onChange(of: inkMode != nil) { _, drawing in
            guard drawing else { return }
            folderFocus.exitTask?.cancel()
            folderFocus.show(nil)
            folderFocus.pointerFolder = nil
            resizableHover.set(nil)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: filter)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: colorFilter)
        // O minimapa e a barra de criar ficam fora do mural (`RootView`).
        .withoutNowPlayingObstacles()
        .modifier(
            DiagramEditSheetHost(
                editing: diagramEditing, model: model, onUpdate: onDiagramUpdate, onInsertCopy: onDiagramDuplicate))
    }

    // MARK: Desenhar

    /// A camada que recebe o desenho com a ferramenta ativa; grava pela sessão ou, sem ela, direto no modelo.
    private func inkInputLayer(mode: InkToolbox.Mode, tools: InkToolbox, area: CanvasZoom.Area) -> some View {
        InkInputLayer(
            mode: mode, color: tools.color, width: tools.width, shapeTool: tools.strokeTool, ink: tools,
            eraserReach: tools.eraserReach, zoom: zoom.zoom, model: model,
            viewport: renderViewport, slack: area.slack, contentSize: area.content, cache: inkCache, state: inkState,
            coordinateSpace: Self.space,
            onAddStroke: { stroke in
                if let onAddStroke { onAddStroke(stroke) } else { _ = model.addStroke(stroke) }
            },
            onRemoveStrokes: { ids in
                if let onRemoveStrokes { onRemoveStrokes(ids) } else { _ = model.removeStrokes(ids: ids) }
            })
    }

    // MARK: Cartões

    @ViewBuilder
    private func cardGroup(
        for item: BoardItem, size cachedSize: BoardSize? = nil, focus: BoardFocus, rendersContent: Bool = true,
        peek: @escaping (UUID) -> FolderPeekContent? = { _ in nil }
    ) -> some View {
        let size = cachedSize ?? displayedSize(of: item)
        if item.kind == .folder {
            cardButton(item, open: [.collection(item.id)], size: size, rendersContent: rendersContent)
                .frame(width: size.width, height: size.height)
                .modifier(cardMoment(for: item))
                .dropTargetHighlight(highlightState(of: item, focus: focus))
                .highPriorityGesture(moveGesture(for: item))
                .onHover { inside in pointerMoved(over: item.id, inside: inside) }
                .modifier(
                    FolderPeekHost(
                        focus: folderFocus, folderID: item.id, reduceMotion: reduceMotion,
                        // A prévia só existe fora da pasta aberta (`folderPeek`): com a pasta aberta ela repetiria os cartões que a
                        // página já mostra. Os cartões da prévia ficam fora da transição da página (`HeroContext.peekCard`).
                        makeContent: { peek(item.id) },
                        makePeek: { content in
                            FolderPeek(
                                content: content, model: model, hero: hero,
                                onOpenChild: { child in
                                    // Subpasta abre como outro nível de pasta; o resto, como página de item.
                                    let isFolder = model.item(id: child)?.kind == .folder
                                    open([.collection(item.id), isFolder ? .collection(child) : .item(child)])
                                },
                                onHover: { inside in pointerMoved(over: item.id, inside: inside) }
                            )
                        }))
        } else if BoardLayout.isResizable(item) {
            cardButton(item, open: [.item(item.id)], size: size, rendersContent: rendersContent)
                .frame(width: size.width, height: size.height)
                .modifier(cardMoment(for: item))
                // A letra e a margem do post-it acompanham o tamanho mostrado, inclusive durante o arrasto do canto.
                .contentScaled(for: item, width: size.width, height: size.height)
                // A alça vem antes do gesto: o arrasto que começa nela chega ao gesto do cartão, que decide pelo canto.
                .modifier(resizeHandle(for: .item(item.id)))
                .resizeCornerPointer(size: size, zoom: zoom.zoom, isEnabled: allowsResizeCornerPointer)
                .resizeProportionFeedback(
                    resizing?.target == .item(item.id) ? resizing?.proportion : nil,
                    calendarSize: resizing?.target == .item(item.id) ? resizing?.calendarSize : nil,
                    corner: resizing?.corner ?? .bottomTrailing, zoom: zoom.zoom,
                    onSnap: { moments?.start(.snap, for: [item.id]) }
                )
                .onHover { inside in resizableHoverChanged(.item(item.id), inside: inside) }
                .highPriorityGesture(moveGesture(for: item))
        } else {
            cardButton(item, open: [.item(item.id)], size: size, rendersContent: rendersContent)
                .frame(width: size.width, height: size.height)
                .modifier(cardMoment(for: item))
                .highPriorityGesture(moveGesture(for: item))
        }
    }

    /// O momento curto do cartão (chegar, receber, encaixar, se desfazer) só na face dele, logo depois do quadro: a prévia da pasta,
    /// a alça e a etiqueta de redimensionar ficam fora do quadro e não passam pelo efeito.
    private func cardMoment(for item: BoardItem) -> CardMomentEffect {
        CardMomentEffect(
            moments: moments, id: item.id, isEnabled: !reduceMotion,
            isDeparting: moments?.isDeparting(item.id) ?? false)
    }

    private func cardButton(
        _ item: BoardItem,
        open destinations: [Destination],
        size: BoardSize? = nil,
        rendersContent: Bool = true
    ) -> some View {
        CardButton(
            item: item,
            model: model,
            hero: hero.card(item.id),
            rendersContent: rendersContent,
            onOpen: { open(destinations) },
            onDelete: onDelete,
            onMoveToBoard: onMoveToBoard,
            onMoveIntoFolder: onMoveIntoFolder,
            onSetColorTag: onSetColorTag,
            onNudge: nudge,
            onRename: onRename,
            onEditCaption: onEditCaption,
            onEditTags: onEditTags,
            onResize: { id, size in commitResize(.item(id), to: size) },
            isStandardSize: size.map { displayedSize in
                let standard = BoardLayout.cardSize(for: item)
                return displayedSize.width == standard.width && displayedSize.height == standard.height
            },
            onToggleReminder: onToggleReminder,
            onToggleMusic: onToggleMusic,
            musicPhase: item.kind == .music ? musicPhase?(item.id) ?? .idle : .idle,
            selection: selection)
    }

    /// Move um cartão solto pelo mesmo caminho do fim do arrasto, sem o gesto.
    private func nudge(_ itemID: UUID, by delta: CGSize) {
        guard let current = model.item(id: itemID)?.position else { return }
        let target = BoardPoint(x: current.x + delta.width, y: current.y + delta.height)
        if let onMove { onMove(itemID, target) } else { model.move(itemID, to: target) }
        onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
    }

    /// O mesmo de `nudge(_:by:)` para um texto livre.
    private func nudgeFreeText(_ freeTextID: UUID, by delta: CGSize) {
        guard let current = model.freeTexts.first(where: { $0.id == freeTextID })?.position else { return }
        let target = BoardPoint(x: current.x + delta.width, y: current.y + delta.height)
        if let onFreeTextMove { onFreeTextMove(freeTextID, target) } else { model.moveFreeText(freeTextID, to: target) }
        onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
    }

    /// Tamanho do cartão na tela: o do arrasto do canto em andamento ou, fora dele, o do domínio (`BoardLayout.size(of:)`).
    private func displayedSize(of item: BoardItem) -> BoardSize {
        if let resizing, resizing.target == .item(item.id) { return resizing.size }
        let size = BoardLayout.size(of: item)
        return BoardSize(width: size.width, height: size.height)
    }

    /// O mesmo de `displayedSize(of:)` para um texto livre.
    private func displayedSize(of freeText: BoardFreeText) -> BoardSize {
        if let resizing, resizing.target == .freeText(freeText.id) { return resizing.size }
        let size = BoardLayout.size(of: freeText)
        return BoardSize(width: size.width, height: size.height)
    }

    private func displayedSizes(for items: [BoardItem], when viewport: CGRect) -> [UUID: BoardSize] {
        guard !viewport.isEmpty else { return [:] }
        return model.rootItemSizes
    }

    private func displayedSizes(for freeTexts: [BoardFreeText], when viewport: CGRect) -> [UUID: BoardSize] {
        guard !viewport.isEmpty else { return [:] }
        return model.freeTextSizes
    }

    private enum DisplayedSizeKind {
        case item
        case freeText
    }

    private func displayedSizeOverride(
        for kind: DisplayedSizeKind, when viewport: CGRect
    ) -> CanvasRenderCulling.SizeOverride? {
        guard !viewport.isEmpty, let resizing else { return nil }
        switch (kind, resizing.target) {
        case (.item, .item(let id)), (.freeText, .freeText(let id)):
            return CanvasRenderCulling.SizeOverride(id: id, size: resizing.size)
        default:
            return nil
        }
    }

    private func displayedSize(
        for item: BoardItem, cachedSizes: [UUID: BoardSize], override: CanvasRenderCulling.SizeOverride?
    ) -> BoardSize {
        if override?.id == item.id, let size = override?.size { return size }
        return cachedSizes[item.id] ?? displayedSize(of: item)
    }

    private func displayedSize(
        for freeText: BoardFreeText, cachedSizes: [UUID: BoardSize], override: CanvasRenderCulling.SizeOverride?
    ) -> BoardSize {
        if override?.id == freeText.id, let size = override?.size { return size }
        return cachedSizes[freeText.id] ?? displayedSize(of: freeText)
    }

    /// Posição do cartão: a gravada mais o arrasto em andamento, ou a do redimensionamento por um canto de cima ou da esquerda.
    private func offset(for item: BoardItem) -> CGSize {
        if let resizing, resizing.target == .item(item.id) {
            return CGSize(width: resizing.origin.x, height: resizing.origin.y)
        }
        let moved = (drag?.id == item.id || drag?.origins[item.id] != nil) ? drag?.translation ?? .zero : .zero
        return CGSize(width: item.position.x + moved.width, height: item.position.y + moved.height)
    }

    private func freeTextOffset(for freeText: BoardFreeText) -> CGSize {
        if let resizing, resizing.target == .freeText(freeText.id) {
            return CGSize(width: resizing.origin.x, height: resizing.origin.y)
        }
        let moved = freeTextDrag?.id == freeText.id ? freeTextDrag?.translation ?? .zero : .zero
        return CGSize(width: freeText.position.x + moved.width, height: freeText.position.y + moved.height)
    }

    /// Ponto para onde o cartão encolhe ao ser guardado: o centro da pasta de destino, medido no
    /// quadro do próprio cartão (por isso pode cair fora de 0...1).
    private func storeAnchor(for item: BoardItem, size cachedSize: BoardSize? = nil) -> UnitPoint {
        guard let drag, drag.id == item.id, let target = drag.tracker?.target, let folder = model.item(id: target)
        else { return .center }
        let size = cachedSize ?? displayedSize(of: item)
        let folderSize = BoardLayout.cardSize(for: .folder)
        let origin = offset(for: item)
        return UnitPoint(
            x: (folder.position.x + folderSize.width / 2 - origin.width) / size.width,
            y: (folder.position.y + folderSize.height / 2 - origin.height) / size.height)
    }

    /// Encolhimento do cartão arrastado (e dos demais do grupo) enquanto o ponteiro está sobre uma pasta:
    /// se deve estar encolhido, o ponteiro no quadro do cartão e a escala mínima dele.
    private func hoverShrinkState(for item: BoardItem, size: BoardSize) -> (isShrunk: Bool, anchor: CGPoint, minScale: CGFloat) {
        let isDragged = drag?.id == item.id || drag?.origins[item.id] != nil
        // A âncora só interessa a quem é arrastado: nos demais fica fixa e não muda a cada evento do arrasto.
        var anchor = CGPoint.zero
        if isDragged {
            let pointer = drag?.pointer ?? .zero
            let origin = offset(for: item)
            anchor = CGPoint(x: pointer.x - origin.width, y: pointer.y - origin.height)
        }
        return (
            isDragged && drag?.tracker?.target != nil,
            anchor,
            FolderHoverShrink.minScale(for: CGSize(width: size.width, height: size.height))
        )
    }

    /// Destaque da pasta: aceso enquanto ela receberia o cartão arrastado.
    private func highlightState(of item: BoardItem, focus: BoardFocus) -> DropHighlightState {
        focus.dropTarget == item.id ? .armed : .none
    }

    /// Abre um nível e desliga o destaque de pasta: a prévia sai na mesma animação em que
    /// a pasta entra, e os cartões dela viajam da prévia para a grade. O véu sai sem animação (`FolderFocusVeil.isCovered`): o
    /// canvas já está coberto pela página que abre.
    private func open(_ destinations: [Destination]) {
        folderFocus.exitTask?.cancel()
        folderFocus.show(nil)
        folderFocus.pointerFolder = nil
        onOpen(destinations)
    }

    // MARK: Arrastar

    /// Arrasto de um cartão solto. O clique simples continua abrindo: o gesto só começa depois
    /// de 4 pontos de movimento e, por ter prioridade sobre o botão, impede que o arrasto abra o cartão.
    /// Soltar sobre uma pasta guarda o cartão nela; pastas também podem ser guardadas, mas só nas
    /// que o domínio aceita (não nela mesma, nas de dentro dela nem além do último nível).
    ///
    /// Num post-it ou numa foto, o arrasto que começa no quadrado de um dos quatro cantos muda o tamanho em vez do lugar, e o canto
    /// oposto fica parado. É este gesto que decide, pelo ponto onde o arrasto começou: um segundo gesto no canto perderia para
    /// este, que tem prioridade.
    private func moveGesture(for item: BoardItem) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if let corner = activeResizeCorner(for: .item(item.id))
                    ?? (drag == nil ? resizeCorner(of: item, at: value.startLocation) : nil)
                {
                    updateResize(.item(item.id), corner: corner, with: value)
                    return
                }
                // Outro cartão ainda está entrando numa pasta: espera a animação terminar.
                guard storing == nil else { return }
                // No começo do arrasto, anota a pasta que já estava sob o ponteiro.
                var current: CardDrag
                if let existing = drag, existing.id == item.id {
                    current = existing
                } else {
                    let selected = selection?.selected ?? []
                    let group =
                        selected.contains(item.id) && selected.count > 1
                        ? model.rootItems.filter { selected.contains($0.id) } : []
                    let origins =
                        group.count > 1
                        // `uniquingKeysWith`: id repetido num mural lido de arquivo ou do iCloud não pode derrubar o arrasto.
                        ? Dictionary(group.map { ($0.id, $0.position) }, uniquingKeysWith: { first, _ in first }) : [:]
                    let movingIDs = origins.isEmpty ? [item.id] : Array(origins.keys)
                    let accepted = movingIDs.dropFirst().reduce(Set(model.folderDestinations(for: movingIDs[0]).map(\.id))) {
                        $0.intersection(model.folderDestinations(for: $1).map(\.id))
                    }.subtracting(movingIDs)
                    let acceptedRootItems = model.rootItems.filter { accepted.contains($0.id) }
                    current = CardDrag(
                        id: item.id, translation: .zero,
                        origins: origins,
                        tracker: FolderDropTracker(
                            startFolder: folderID(
                                at: value.startLocation,
                                among: acceptedRootItems,
                                excluding: item.id)),
                        acceptedRootItems: acceptedRootItems)
                }
                current.translation = current.groupTranslation(value.translation)
                current.pointer = value.location
                current.tracker?.update(
                    folderUnderPointer: folderID(
                        at: value.location,
                        among: current.acceptedRootItems,
                        excluding: item.id))
                if !current.origins.isEmpty { folderFocus.show(nil) }
                drag = current
            }
            .onEnded { value in
                if let corner = activeResizeCorner(for: .item(item.id))
                    ?? (drag == nil ? resizeCorner(of: item, at: value.startLocation) : nil)
                {
                    endResize(.item(item.id), corner: corner, with: value)
                    return
                }
                guard storing == nil, var final = drag, final.id == item.id else { return }
                if !final.origins.isEmpty {
                    final.tracker?.update(
                        folderUnderPointer: folderID(
                            at: value.location, among: final.acceptedRootItems, excluding: item.id))
                    if let destination = final.tracker?.target {
                        HapticFeedback.play()
                        if let onMoveGroupIntoFolder {
                            onMoveGroupIntoFolder(final.origins, destination)
                        } else {
                            _ = model.moveGroupIntoFolder(final.origins, folderID: destination)
                        }
                        drag = nil
                        onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
                        folderFocus.show(folderFocus.pointerFolder)
                        return
                    }
                    let translation = final.groupTranslation(value.translation)
                    let positions = final.origins.mapValues {
                        BoardPoint(x: $0.x + translation.width, y: $0.y + translation.height)
                    }
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        if let onMoveGroup {
                            onMoveGroup(final.origins, positions)
                        } else if final.origins.allSatisfy({ model.item(id: $0.key)?.position == $0.value }) {
                            model.arrange(positions)
                        }
                        drag = nil
                    }
                    onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
                    folderFocus.show(folderFocus.pointerFolder)
                    return
                }
                // Decide pelo ponto em que o botão foi solto: num arrasto rápido ele pode não ter
                // chegado num `onChanged`, e o destino anotado estaria atrasado.
                final.translation = value.translation
                final.tracker?.update(
                    folderUnderPointer: folderID(
                        at: value.location,
                        among: final.acceptedRootItems,
                        excluding: item.id))
                if let folderID = final.tracker?.target {
                    HapticFeedback.play()
                    drag = final
                    store(item, in: folderID)
                    return
                }
                let target = BoardPoint(
                    x: item.position.x + value.translation.width, y: item.position.y + value.translation.height)
                // Sem animação: o cartão já está onde o ponteiro o deixou.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let onMove { onMove(item.id, target) } else { model.move(item.id, to: target) }
                    drag = nil
                }
                onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
                folderFocus.show(folderFocus.pointerFolder)
            }
    }

    /// Arrasto de um texto livre. Como no post-it, o arrasto que começa no quadrado de um dos quatro cantos muda o tamanho em vez
    /// do lugar.
    private func freeTextMoveGesture(for freeText: BoardFreeText) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                if let corner = activeResizeCorner(for: .freeText(freeText.id))
                    ?? (freeTextDrag == nil ? resizeCorner(of: freeText, at: value.startLocation) : nil)
                {
                    updateResize(.freeText(freeText.id), corner: corner, with: value)
                    return
                }
                freeTextDrag = FreeTextDrag(id: freeText.id, translation: value.translation)
            }
            .onEnded { value in
                if let corner = activeResizeCorner(for: .freeText(freeText.id))
                    ?? (freeTextDrag == nil ? resizeCorner(of: freeText, at: value.startLocation) : nil)
                {
                    endResize(.freeText(freeText.id), corner: corner, with: value)
                    return
                }
                let target = BoardPoint(
                    x: freeText.position.x + value.translation.width,
                    y: freeText.position.y + value.translation.height
                )
                // Sem animação: o texto já está onde o ponteiro o deixou.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if let onFreeTextMove {
                        onFreeTextMove(freeText.id, target)
                    } else {
                        model.moveFreeText(freeText.id, to: target)
                    }
                    freeTextDrag = nil
                }
                onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
            }
    }

    // MARK: Redimensionar

    /// O canto já capturado no início do redimensionamento deste alvo: se a seleção por ⌘ abrir durante o arrasto, soltar a alça
    /// continua concluindo o tamanho ajustado pelo canto de partida.
    private func activeResizeCorner(for target: ResizeDrag.Target) -> ResizeCorner? {
        guard let resizing, resizing.target == target else { return nil }
        return resizing.corner
    }

    /// O canto de um post-it ou de uma foto que um arrasto começado em `point` (em pontos do mural) pegou, ou `nil` se ele só move.
    /// Com o seletor de ⌘ aberto não há canto, e o arrasto volta a mover.
    private func resizeCorner(of item: BoardItem, at point: CGPoint) -> ResizeCorner? {
        guard BoardLayout.isResizable(item), selection?.isActive != true else { return nil }
        return resizeCorner(at: point, origin: item.position, size: BoardLayout.size(of: item))
    }

    /// O mesmo de `resizeCorner(of:at:)` para um texto livre.
    private func resizeCorner(of freeText: BoardFreeText, at point: CGPoint) -> ResizeCorner? {
        guard selection?.isActive != true else { return nil }
        return resizeCorner(at: point, origin: freeText.position, size: BoardLayout.size(of: freeText))
    }

    /// O quadrado de cada canto tem 18 pontos de tela, ou seja `18 / zoom` pontos do mural, como o da alça (`ResizeCornerHit`).
    /// Num elemento que fica pequeno na tela só existe o canto de baixo à direita, para sobrar onde pegar e mover. O ponto de
    /// partida é medido no tamanho gravado: o arrasto ainda não tinha mudado nada.
    private func resizeCorner(at point: CGPoint, origin: BoardPoint, size: (width: Double, height: Double)) -> ResizeCorner? {
        ResizeCornerHit.corner(
            at: CGPoint(x: point.x - origin.x, y: point.y - origin.y),
            size: CGSize(width: size.width, height: size.height), zoom: zoom.zoom)
    }

    /// O quadro (posição e tamanho) que o arrasto do canto dá ao elemento, a partir do quadro gravado. A mesma conta vale enquanto
    /// o ponteiro se move e ao soltar, quando o estado ao vivo pode já ter sido limpo. Numa foto, o tamanho encaixa nas proporções
    /// da lista quando passa perto delas, e a proporção do encaixe vem junto. `nil` se o elemento deixou de existir.
    private func resizedFrame(
        for target: ResizeDrag.Target, corner: ResizeCorner, translation: CGSize, keepingProportion: Bool
    ) -> (origin: BoardPoint, size: BoardSize, proportion: ImageProportion?)? {
        switch target {
        case .item(let id):
            guard let item = model.item(id: id) else { return nil }
            return BoardLayout.resizedFrame(
                of: item, corner: corner, deltaWidth: translation.width, deltaHeight: translation.height,
                keepingProportion: keepingProportion,
                visibleSize: BoardSize(
                    width: zoom.metrics.containerSize.width / zoom.zoom, height: zoom.metrics.containerSize.height / zoom.zoom),
                keepingCalendarSize: resizing?.target == target ? resizing?.calendarSize : nil)
        case .freeText(let id):
            guard let freeText = model.freeText(id: id) else { return nil }
            let frame = BoardLayout.resizedFrame(
                of: freeText, corner: corner, deltaWidth: translation.width, deltaHeight: translation.height,
                keepingProportion: keepingProportion)
            return (frame.origin, frame.size, nil)
        }
    }

    /// Atualiza o quadro ao vivo. Com Shift, mantém a proporção do tamanho de partida.
    private func updateResize(_ target: ResizeDrag.Target, corner: ResizeCorner, with value: DragGesture.Value) {
        let keepsProportion = NSEvent.modifierFlags.contains(.shift)
        guard
            let frame = resizedFrame(
                for: target, corner: corner, translation: value.translation, keepingProportion: keepsProportion)
        else { return }
        let isCalendar = target.itemID.flatMap { model.item(id: $0) }.map(BoardLayout.isCalendarEventCard) ?? false
        resizing = ResizeDrag(
            target: target, corner: corner, origin: frame.origin, size: frame.size, keepsProportion: keepsProportion,
            proportion: frame.proportion, calendarSize: isCalendar ? CalendarCardSize.nearest(to: frame.size) : nil)
    }

    /// Grava o quadro em que o arrasto terminou, sem animação: o elemento já está onde o ponteiro o deixou. Recalcula pelo ponto
    /// onde o botão foi solto, e não pelo último quadro ao vivo, que num arrasto rápido pode estar atrasado. A proporção é a do
    /// último movimento, para o valor gravado ser o que a pessoa via.
    private func endResize(_ target: ResizeDrag.Target, corner: ResizeCorner, with value: DragGesture.Value) {
        let keepsProportion = resizing?.target == target ? resizing?.keepsProportion : nil
        let frame = resizedFrame(
            for: target, corner: corner, translation: value.translation,
            keepingProportion: keepsProportion ?? NSEvent.modifierFlags.contains(.shift))
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if let frame { commitResize(target, to: frame.size, at: corner == .bottomTrailing ? nil : frame.origin) }
            resizing = nil
        }
        onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
    }

    /// Entrega o tamanho a quem grava: a sessão, ou direto o modelo quando o mural roda sem sessão. `nil` volta ao padrão. Com
    /// `origin`, grava também a posição numa só alteração (cantos da esquerda e de cima); sem ela, a posição não muda, como nos
    /// menus de tamanho, que mantêm o canto de cima, à esquerda, parado.
    private func commitResize(_ target: ResizeDrag.Target, to size: BoardSize?, at origin: BoardPoint? = nil) {
        switch (target, origin) {
        case (.item(let id), nil):
            if let onResize { onResize(id, size) } else { _ = model.resize(id, to: size) }
        case (.item(let id), .some(let origin)):
            if let onResizeFrame { onResizeFrame(id, size, origin) } else { _ = model.resize(id, to: size, at: origin) }
        case (.freeText(let id), nil):
            if let onFreeTextResize { onFreeTextResize(id, size) } else { _ = model.resizeFreeText(id, to: size) }
        case (.freeText(let id), .some(let origin)):
            if let onFreeTextResizeFrame {
                onFreeTextResizeFrame(id, size, origin)
            } else {
                _ = model.resizeFreeText(id, to: size, at: origin)
            }
        }
    }

    /// O cursor de redimensionar dos cantos só aparece quando nada é movido, sem o seletor de ⌘ e sem o retângulo de Shift.
    private var allowsResizeCornerPointer: Bool {
        selection?.isActive != true && drag == nil && freeTextDrag == nil && !isMarqueeActive
    }

    /// A alça aparece com o ponteiro sobre o elemento ou durante o arrasto do canto; some com o seletor de ⌘ aberto e enquanto
    /// qualquer elemento está sendo movido ou o retângulo de Shift está aberto. O ponteiro, a alça lê sozinha.
    private func resizeHandle(for target: ResizeDrag.Target) -> HoveredResizeHandle {
        let isAllowed = selection?.isActive != true
        return HoveredResizeHandle(
            hover: resizableHover, target: target, showsAlways: isAllowed && resizing?.target == target,
            showsOnHover: isAllowed && resizing == nil && drag == nil && freeTextDrag == nil && !isMarqueeActive, zoom: zoom.zoom)
    }

    private func resizableHoverChanged(_ target: ResizeDrag.Target, inside: Bool) {
        if inside {
            resizableHover.set(target)
        } else if resizableHover.targetIgnoringObservation == target {
            resizableHover.set(nil)
        }
    }

    /// Aceita o drop no domínio imediatamente. A animação de armazenamento não
    /// pode atrasar a mudança de parentID nem a persistência da sessão.
    ///
    /// Não reabre a prévia da pasta aqui: o ponteiro continua em cima dela, e abri-la animada fora da transação, no mesmo quadro
    /// em que o filho acabou de entrar, juntava a animação da prévia ao instante do soltar. `FolderFocus.pointerFolder` segue anotado, então a
    /// prévia volta no próximo movimento do ponteiro sobre a pasta (`pointerMoved`).
    private func store(_ item: BoardItem, in folderID: UUID) {
        let signpost = MuralSignposts.interaction.beginInterval("Guardar na pasta")
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if let onMoveIntoFolder { onMoveIntoFolder(item.id, folderID) } else { model.moveIntoFolder(item.id, folderID: folderID) }
            drag = nil
            storing = nil
        }
        moments?.start(.receive, for: [folderID])
        MuralSignposts.interaction.endInterval("Guardar na pasta", signpost)
        onCanvasChange(boardID, generation, zoom.confirmedWorkspace())
    }

    /// Pasta solta sob um ponto do mural, sem contar o cartão arrastado e só entre as que o
    /// domínio aceita como destino: o soltar nunca é recusado em silêncio.
    private func folderID(at point: CGPoint, among candidates: [BoardItem], excluding id: UUID) -> UUID? {
        BoardLayout.folderID(at: BoardPoint(x: point.x, y: point.y), among: candidates, excluding: id)
    }

    /// Atualiza a pasta sob o ponteiro, pelo cartão dela ou pela prévia (`FolderFocus.pointerMoved`, com a saída adiada).
    /// A pasta sob o ponteiro, esperando a intenção ou já em foco, saiu do mural (apagada, desfeita, guardada em outra): o cartão
    /// dela some sem avisar a saída do ponteiro, e sem isto o véu ligaria (ou ficaria ligado) sem prévia até o ponteiro mexer.
    private func dropFocusOfMissingFolder() {
        guard let id = folderFocus.pointerFolder ?? folderFocus.folderIgnoringObservation,
            model.item(id: id).map({ $0.parentID != nil }) ?? true
        else { return }
        folderFocus.pointerFolder = nil
        folderFocus.exitTask?.cancel()
        folderFocus.show(nil)
    }

    private func pointerMoved(over folderID: UUID, inside: Bool) {
        folderFocus.pointerMoved(
            over: folderID, inside: inside, isIdle: drag == nil && !isDragging && !isMarqueeActive,
            isDragging: { drag != nil || isDragging })
    }

    /// A prévia da pasta sob o ponteiro: os filhos mais novos, o lado e a forma. O motor roda uma vez por pasta e só de novo
    /// quando a pasta, o mural, o zoom ou a região visível mudam. Os vizinhos são só os cartões visíveis.
    private func folderPeek(
        for folderID: UUID, among renderedItems: [BoardItem], visualIDs: Set<UUID>, sizes: [UUID: BoardSize],
        override: CanvasRenderCulling.SizeOverride?, freeTexts: [BoardFreeText], freeTextSizes: [UUID: BoardSize],
        freeTextOverride: CanvasRenderCulling.SizeOverride?
    ) -> FolderPeekContent? {
        guard !hero.presented.contains(folderID), let folder = model.item(id: folderID), folder.kind == .folder,
            folder.parentID == nil
        else { return nil }
        let size = displayedSize(for: folder, cachedSizes: sizes, override: override)
        let frame = CGRect(x: folder.position.x, y: folder.position.y, width: size.width, height: size.height)
        // A área útil de agora (sem a barra da janela e a lista de murais por cima), sem a folga de pré-carregamento do recorte e
        // sem as bordas onde ficam os controles flutuantes (a barra de criar cartões e o zoom, embaixo). `visibleRect` não é
        // observado: a conta não roda durante a rolagem, só quando a pasta volta a ser pedida.
        let insets = Self.peekScreenInsets
        let screen = zoom.usableRect.offsetBy(dx: -zoom.canvasOrigin.x, dy: -zoom.canvasOrigin.y)
        let usable = CGRect(
            x: screen.minX + insets.leading, y: screen.minY + insets.top,
            width: max(0, screen.width - insets.leading - insets.trailing),
            height: max(0, screen.height - insets.top - insets.bottom))
        let key = FolderPeekCache.Key(
            folderID: folderID, folder: frame, revision: model.boardRevision, zoom: zoom.zoom, viewport: renderViewport,
            usable: usable.snapped(to: 8))
        return peekCache.content(for: key) {
            let children = FolderPeekContent.children(of: folderID, in: model)
            let cards = renderedItems.lazy
                .filter { $0.id != folderID && visualIDs.contains($0.id) }
                .map { item in
                    let size = displayedSize(for: item, cachedSizes: sizes, override: override)
                    return CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height)
                }
            // Os textos livres do mural também cobrem o que está atrás: contam como cartões vizinhos.
            let texts = freeTexts.lazy.map { text in
                let size = displayedSize(for: text, cachedSizes: freeTextSizes, override: freeTextOverride)
                return CGRect(x: text.position.x, y: text.position.y, width: size.width, height: size.height)
            }
            let obstacles = Array(cards) + Array(texts)
            let visible = CanvasRenderCulling.logicalVisibleRect(usable, zoom: zoom.zoom)
            return FolderPeekContent.make(
                folderID: folderID, folder: frame, children: children, visible: visible, obstacles: obstacles)
        }
    }

    /// As linhas das ligações com os quadros de agora: a posição com o arrasto em andamento ou o redimensionamento por um canto
    /// (`offset(for:)`) e o tamanho mostrado. Sem ligação no mural, não faz conta nenhuma.
    private func connectorLines(
        sizes: [UUID: BoardSize], override: CanvasRenderCulling.SizeOverride?
    ) -> [ConnectorGeometry.Line] {
        guard !model.board.connectors.isEmpty else { return [] }
        connectorCache.update(for: model)
        let roots = connectorCache.rootItems
        return ConnectorGeometry.lines(for: connectorCache.resolved) { id in
            guard let item = roots[id] else { return nil }
            let size = displayedSize(for: item, cachedSizes: sizes, override: override)
            let origin = offset(for: item)
            return CGRect(x: origin.width, y: origin.height, width: size.width, height: size.height)
        }
    }

    /// Os cartões soltos que a ferramenta de ligar acerta, de baixo para cima: as fotos primeiro, porque ficam por baixo dos outros
    /// cartões (`BoardFocus.layer`).
    private func connectorTargets(
        of items: [BoardItem], sizes: [UUID: BoardSize], override: CanvasRenderCulling.SizeOverride?
    ) -> [ConnectorInputLayer.Target] {
        let frames = cardFrames(of: items, displayedSizes: sizes, sizeOverride: override)
        let ordered = items.filter { $0.kind == .image } + items.filter { $0.kind != .image }
        return ordered.compactMap { item in frames[item.id].map { ConnectorInputLayer.Target(id: item.id, frame: $0) } }
    }

    /// Quadro de cada cartão solto, em pontos do mural, no tamanho mostrado; a pasta conta só o cartão, sem o leque.
    private func cardFrames(
        of items: [BoardItem], displayedSizes: [UUID: BoardSize] = [:], sizeOverride: CanvasRenderCulling.SizeOverride? = nil
    ) -> [UUID: CGRect] {
        var frames: [UUID: CGRect] = [:]
        frames.reserveCapacity(items.count)
        for item in items {
            let size = displayedSize(for: item, cachedSizes: displayedSizes, override: sizeOverride)
            frames[item.id] = CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height)
        }
        return frames
    }
}

/// Cartão em arrasto e quanto já andou desde que o gesto começou, em pontos do mural.
/// Escala e deslocamento visuais da pinça. As leituras de `liveScale`, `liveAnchor` e `liveTranslation` ficam no `body`
/// deste modificador, e não no do canvas, para a árvore de cartões não ser reavaliada a cada passo do gesto.
private struct LiveZoomEffect: ViewModifier {
    let zoom: CanvasZoomController
    let layoutSize: CGSize

    func body(content: Content) -> some View {
        content
            .scaleEffect(zoom.liveScale, anchor: unitPoint(zoom.liveAnchor, in: layoutSize))
            .offset(zoom.liveTranslation)
    }

    /// Ponto em coordenadas do conteúdo convertido para a âncora relativa de `scaleEffect`.
    private func unitPoint(_ point: CGPoint, in size: CGSize) -> UnitPoint {
        guard size.width > 0, size.height > 0 else { return .topLeading }
        return UnitPoint(x: point.x / size.width, y: point.y / size.height)
    }
}

/// O post-it, a foto ou o texto livre com o ponteiro em cima, fora do estado do mural: lido só pela alça (`HoveredResizeHandle`).
@MainActor
@Observable
final class ResizableHover {
    private(set) var target: ResizeDrag.Target?
    /// O mesmo alvo, lido sem observação: o recorte do mural mantém montado o texto livre sob o ponteiro (a saída do ponteiro
    /// precisa chegar a ele) sem o corpo do mural passar a depender do ponteiro.
    @ObservationIgnored private(set) var targetIgnoringObservation: ResizeDrag.Target?

    func set(_ next: ResizeDrag.Target?) {
        targetIgnoringObservation = next
        if target != next { target = next }
    }
}

/// A alça de redimensionar de um elemento, a única leitora do ponteiro sobre os cartões (`ResizableHover`).
private struct HoveredResizeHandle: ViewModifier {
    let hover: ResizableHover
    let target: ResizeDrag.Target
    /// Durante o arrasto do canto deste elemento.
    let showsAlways: Bool
    /// Nada é movido nem marcado agora: o ponteiro em cima basta.
    let showsOnHover: Bool
    let zoom: CGFloat

    func body(content: Content) -> some View {
        content.resizeHandle(isVisible: showsAlways || (showsOnHover && hover.target == target), zoom: zoom)
    }
}

struct CardDrag {
    var id: UUID
    var translation: CGSize
    /// Ponteiro em pontos do mural; é para onde os cartões encolhem sobre uma pasta.
    var pointer = CGPoint.zero
    var origins: [UUID: BoardPoint]
    /// Acompanha a pasta que receberia o cartão (pastas também podem ser guardadas).
    var tracker: FolderDropTracker?
    /// Pastas soltas já filtradas para não reconstruir a lista a cada evento de ponteiro.
    var acceptedRootItems: [BoardItem]

    /// O deslocamento do grupo marcado, que para quando o cartão mais à esquerda (ou mais acima) chega ao limite do mural
    /// (`BoardLayout.minimumCoordinate`), o mesmo do cartão sozinho. Um cartão que já estava além do limite não empurra o grupo.
    func groupTranslation(_ translation: CGSize) -> CGSize {
        guard !origins.isEmpty else { return translation }
        let minX = origins.values.map(\.x).min() ?? 0
        let minY = origins.values.map(\.y).min() ?? 0
        let floorX = min(0, (BoardLayout.minimumCoordinate - minX).rounded(.up))
        let floorY = min(0, (BoardLayout.minimumCoordinate - minY).rounded(.up))
        return CGSize(width: max(floorX, translation.width.rounded()), height: max(floorY, translation.height.rounded()))
    }
}

private struct FreeTextDrag: Equatable {
    var id: UUID
    var translation: CGSize
}
