import MuralDiagram
import MuralKit
import SwiftUI

/// A preferência de mostrar o minimapa (padrão: ligado). O menu Visualizar e o item da barra de ferramentas leem a mesma chave.
enum MinimapPreference {
    static let storageKey = "showsMinimap"
}

/// O minimapa no canto de baixo à direita do mural: aparece quando o mural, no zoom de agora, passa da janela.
///
/// Lê a preferência, o zoom, o tamanho da janela, a caixa dos cartões e, para decidir se aparece, a área visível publicada
/// (`minimapViewport.rect`): o corpo roda a cada passo publicado da rolagem e por isso fica mínimo, e o desenho dos cartões mora
/// no cache guardado aqui, que sobrevive ao minimapa sumir e voltar. Rolar não reavalia o `RootView`.
struct MinimapOverlay: View {
    let model: BoardModel
    let zoom: CanvasZoomController
    /// Falso com uma pasta ou página aberta por cima do mural, ou enquanto ele ainda restaura a posição.
    let isAvailable: Bool
    /// Verdadeiro quando a barra de criar cartões está embaixo (mural editável): o minimapa sobe para não ficar sob ela.
    let clearsCreationBar: Bool

    @AppStorage(MinimapPreference.storageKey) private var showsMinimap = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// O que está na tela: segue `isVisible`, mas sempre com o esmaecimento. A troca que vem do fim de uma pinça acontece na transação
    /// sem animação do zoom (`CanvasZoomController.commit`), que também desligava o `.animation(_:value:)`: o minimapa sumia de uma vez.
    @State private var isShown = false
    /// O desenho dos cartões, guardado aqui e não no `MinimapView`: o minimapa some e volta ao rolar, e cada sumiço destruiria o
    /// cache (cartões e traços simplificados), refeito inteiro na volta.
    @State private var cache = MinimapArtworkCache()

    /// A mesma margem do miniplayer e da barra de criar (`NowPlayingPlacement.margin`).
    private static let edgeMargin: CGFloat = 18
    /// A faixa que a barra de criar ocupa embaixo (margem de 18 + cerca de 38 de altura) e uma folga. A barra pode ocupar mais
    /// de 800 pt de largura e chegar ao canto, então o minimapa sobe em vez de depender da largura da janela.
    static let creationBarClearance: CGFloat = 68

    private var isVisible: Bool {
        showsMinimap && isAvailable
            && MinimapGeometry.needsMinimap(
                content: zoom.contentGeometry?.bounds, visible: zoom.minimapViewport.rect, wasShown: isShown)
    }

    /// A área visível só é publicada com o minimapa ligado: o aviso de "tem conteúdo fora da vista" precisa dela mesmo com o
    /// minimapa escondido.
    private var tracksViewport: Bool { showsMinimap && isAvailable }

    var body: some View {
        ZStack {
            if isShown {
                MinimapView(model: model, zoom: zoom, cache: cache)
                    .padding(.trailing, Self.edgeMargin)
                    .padding(.bottom, clearsCreationBar ? Self.creationBarClearance : Self.edgeMargin)
                    .transition(.opacity)
            }
        }
        .onChange(of: tracksViewport, initial: true) { _, tracks in
            if tracks { zoom.minimapViewport.activate() } else { zoom.minimapViewport.deactivate() }
        }
        .onChange(of: isVisible, initial: true) { _, visible in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { isShown = visible }
        }
    }
}

/// O controle de vidro: o desenho dos cartões, o retângulo da janela por cima e o clique e o arrasto que levam a janela até lá.
struct MinimapView: View {
    let model: BoardModel
    let zoom: CanvasZoomController
    /// Os caminhos dos cartões, refeitos só quando o mural muda de revisão (o dono é o `MinimapOverlay`).
    let cache: MinimapArtworkCache
    /// A geometria no instante em que o arrasto começou. Durante o arrasto a janela anda e, se ela passa da beira do conteúdo,
    /// a caixa do minimapa cresce; sem congelar, o ponto sob o ponteiro mudaria de lugar a cada passo e a janela fugiria.
    @State private var frozenGeometry: MinimapGeometry?
    /// Volta sozinho a falso, inclusive quando o gesto é cancelado sem `onEnded`.
    @GestureState private var isNavigating = false
    @Environment(\.colorScheme) private var colorScheme

    private static let corner: CGFloat = 14

    /// Grava a mesma preferência do menu Visualizar; o `MinimapOverlay` a observa e tira o minimapa da tela.
    private static func hide() { AppearancePreferences.appDefaults.set(false, forKey: MinimapPreference.storageKey) }

    var body: some View {
        let artwork = cache.artwork(for: model)
        let size = MinimapGeometry.frameSize(forContent: artwork.bounds)
        MinimapScene(
            artwork: artwork, size: size, corner: Self.corner, source: zoom.minimapViewport, frozen: frozenGeometry,
            palette: MinimapPalette(colorScheme: colorScheme), zoom: zoom, hide: Self.hide
        )
        .frame(width: size.width, height: size.height)
        .contentShape(.rect(cornerRadius: Self.corner))
        .gesture(navigation(artwork: artwork, size: size))
        .contextMenu { Button("Ocultar Minimapa", action: Self.hide) }
        .nowPlayingObstacle()
        // A área visível só é publicada enquanto o minimapa está na tela.
        .onChange(of: isNavigating) { _, active in
            guard !active else { return }
            frozenGeometry = nil
            zoom.finishMinimapNavigation()
        }
    }

    /// Clicar leva o centro da janela ao ponto; arrastar o acompanha. O mural rola sem animação, então Reduzir Movimento não muda nada.
    private func navigation(artwork: MinimapArtwork, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isNavigating) { _, state, _ in state = true }
            .onChanged { value in
                let geometry =
                    frozenGeometry
                    ?? MinimapGeometry(content: artwork.bounds, size: size)
                guard let geometry else { return }
                frozenGeometry = geometry
                zoom.scroll(toCenter: geometry.muralPoint(forMinimap: value.location))
            }
    }
}

/// O que se vê dentro do vidro. É a única parte que lê a área visível, então só ela é reavaliada a cada quadro de rolagem, e o
/// que faz é pouco: refazer a conta da geometria e mover um retângulo.
private struct MinimapScene: View {
    let artwork: MinimapArtwork
    let size: CGSize
    let corner: CGFloat
    let source: MinimapViewport
    /// A geometria congelada durante um arrasto; `nil` fora dele.
    let frozen: MinimapGeometry?
    let palette: MinimapPalette
    let zoom: CanvasZoomController
    let hide: () -> Void

    var body: some View {
        let visible = source.rect
        let geometry = frozen ?? MinimapGeometry(content: artwork.bounds, size: size)
        ZStack(alignment: .topLeading) {
            if let geometry {
                MinimapCardsLayer(artwork: artwork, geometry: geometry, palette: palette)
                    .equatable()
                MinimapViewportMarker(rect: geometry.indicatorRect(forVisible: visible))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: corner))
        .glassEffect(.regular, in: .rect(cornerRadius: corner))
        // O elemento acessível fica por fora do vidro para não sumir do VoiceOver e do XCUITest. O estado vai no rótulo: o valor
        // de um elemento que não é controle não chega ao XCUITest no macOS.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel(visible: visible)))
        // Sem papel o elemento único sai como "desconhecido"; é uma imagem do mural, com ações próprias.
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("minimap")
        .accessibilityAction(named: Text("Ir para o centro"), goToCenter)
        .accessibilityAction(named: Text("Ocultar Minimapa"), hide)
    }

    /// "Minimapa, mostrando 35 % do mural". Texto pronto (`verbatim`): o `%` solto numa chave localizada viraria formato.
    private func accessibilityLabel(visible: CGRect) -> String {
        guard let bounds = artwork.bounds else { return String(localized: "Minimapa", comment: "Rótulo falado do minimapa do mural") }
        let percent = Int((MinimapGeometry.visibleFraction(visible: visible, content: bounds) * 100).rounded())
        return String(
            localized: "Minimapa, mostrando \(percent) % do mural",
            comment: "Rótulo falado do minimapa. O valor é a porcentagem do mural que a janela mostra, como 35.")
    }

    private func goToCenter() {
        guard let bounds = artwork.bounds else { return }
        zoom.scroll(toCenter: CGPoint(x: bounds.midX, y: bounds.midY))
        zoom.finishMinimapNavigation()
    }
}

/// Os cartões do mural desenhados de uma vez. Comparável pela revisão do mural, pela geometria e pela aparência: um quadro de
/// rolagem que não muda nada disso não redesenha (o retângulo da janela é outra camada).
private struct MinimapCardsLayer: View, Equatable {
    let artwork: MinimapArtwork
    let geometry: MinimapGeometry
    let palette: MinimapPalette

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.artwork.revision == rhs.artwork.revision && lhs.geometry == rhs.geometry && lhs.palette == rhs.palette
    }

    var body: some View {
        // As cores são resolvidas aqui, fora do `Canvas`: o tema é do ator principal.
        let layers = artwork.layers.map { ($0.path, palette.fill(for: $0.style)) }
        let inkLayers = artwork.inkLayers.map { ($0.path, palette.inkColor($0.color, isHighlighter: $0.isHighlighter)) }
        let geometry = geometry
        let outline = palette.outline
        Canvas { context, _ in
            // Os caminhos estão em pontos do mural; o contexto leva tudo para o minimapa de uma vez.
            context.translateBy(x: geometry.offset.x, y: geometry.offset.y)
            context.scaleBy(x: geometry.scale, y: geometry.scale)
            let hairline = MinimapPalette.outlineWidth / geometry.scale
            // A tinta fica por baixo dos cartões, em linhas de 1 ponto de TELA (por isso dividida pela escala).
            let inkStyle = StrokeStyle(lineWidth: 1 / geometry.scale, lineCap: .round, lineJoin: .round)
            for (path, color) in inkLayers { context.stroke(path, with: .color(color), style: inkStyle) }
            for (path, fill) in layers {
                context.fill(path, with: .color(fill.base))
                if let wash = fill.wash { context.fill(path, with: .color(wash)) }
                context.stroke(path, with: .color(outline), lineWidth: hairline)
            }
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .allowsHitTesting(false)
    }
}

/// O retângulo do que a janela mostra agora, com a borda na cor de destaque. Uma forma (não só cor), então vale também com
/// "Diferenciar sem cor".
private struct MinimapViewportMarker: View {
    let rect: CGRect

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.accentColor.opacity(0.14))
            .stroke(Color.accentColor, lineWidth: 1.5)
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

// MARK: Desenho pronto

/// Um grupo de cartões do mesmo estilo como um só caminho, em pontos do mural.
struct MinimapLayer {
    let style: MinimapCardStyle
    let path: Path
}

/// O desenho de um mural para o minimapa: os caminhos prontos e a caixa de tudo.
struct MinimapArtwork {
    let revision: UInt64
    let bounds: CGRect?
    let layers: [MinimapLayer]
    let inkLayers: [MinimapInkLayer]
}

/// Os traços de uma cor (e ferramenta) como um só caminho, em pontos do mural.
struct MinimapInkLayer {
    let color: InkColor
    let isHighlighter: Bool
    let path: Path
}

/// Guarda o desenho do mural até a revisão mudar. Refazer os caminhos de 2 000 cartões a cada quadro seria desperdício; por
/// revisão custa uma passada. Quem lê `boardRevision` no `body` é reavaliado a cada mudança do mural, e só então os cartões são
/// lidos de novo.
@MainActor
final class MinimapArtworkCache {
    private var artwork: MinimapArtwork?
    /// Os traços já simplificados, por id. Um traço não muda depois de criado; a quantidade de pontos cobre um traço de mesmo id
    /// trocado por outro (importação, iCloud). Quem sumiu do mural sai a cada montagem.
    private var inkLines: [UUID: MinimapInkLine] = [:]
    /// De que mural é o desenho guardado: a revisão é contada por mural, e o cache vive mais que um modelo (a sessão recarregada).
    private var modelID: ObjectIdentifier?

    #if DEBUG
    /// Quantas vezes o desenho de cada mural foi montado: os testes provam que o minimapa reaparecer não o refaz.
    private(set) static var builds: [ObjectIdentifier: Int] = [:]
    #endif

    func artwork(for model: BoardModel) -> MinimapArtwork {
        let revision = model.boardRevision
        if let artwork, artwork.revision == revision, modelID == ObjectIdentifier(model) { return artwork }
        modelID = ObjectIdentifier(model)
        #if DEBUG
        Self.builds[ObjectIdentifier(model), default: 0] += 1
        #endif
        var lines: [UUID: MinimapInkLine] = [:]
        lines.reserveCapacity(model.board.ink.count)
        for stroke in model.board.ink {
            if let known = inkLines[stroke.id], known.pointCount == stroke.points.count {
                lines[stroke.id] = known
            } else if let line = MinimapInkLine(stroke) {
                lines[stroke.id] = line
            }
        }
        inkLines = lines
        // Na ordem do mural, não do dicionário: a ordem dos traços dentro de cada cor é a do desenho.
        let ordered = model.board.ink.compactMap { lines[$0.id] }
        let content = MinimapContent(
            revision: revision,
            items: model.rootItems, itemSizes: model.rootItemSizes,
            freeTexts: model.freeTexts, freeTextSizes: model.freeTextSizes,
            ink: ordered,
            diagramFrames: model.board.diagrams.flatMap { diagram in
                diagram.diagram.nodes.map {
                    CGRect(x: diagram.position.x + $0.x, y: diagram.position.y + $0.y, width: $0.width, height: $0.height)
                }
            })
        let built = MinimapArtwork(
            revision: revision, bounds: content.bounds,
            layers: content.groups.map { MinimapLayer(style: $0.style, path: Self.path(of: $0.frames)) },
            inkLayers: content.inkGroups.map {
                MinimapInkLayer(color: $0.color, isHighlighter: $0.isHighlighter, path: Self.path(ofLines: $0.lines))
            })
        artwork = built
        return built
    }

    /// Cada linha é um subcaminho. Um ponto só vira um pingo (linha de comprimento zero, que a ponta redonda desenha).
    static func path(ofLines lines: [[CGPoint]]) -> Path {
        var path = Path()
        for line in lines {
            guard let first = line.first else { continue }
            path.move(to: first)
            if line.count == 1 { path.addLine(to: first) } else { path.addLines(Array(line.dropFirst())) }
        }
        return path
    }

    /// Os cantos têm o raio real dos cartões (`Theme.cardCorner`): com o mural reduzido a uma fração, a escala os apaga; com poucos
    /// cartões e o minimapa grande em relação a eles, aparecem.
    static func path(of frames: [CGRect]) -> Path {
        var path = Path()
        let corner = CGSize(width: Theme.cardCorner, height: Theme.cardCorner)
        for frame in frames { path.addRoundedRect(in: frame, cornerSize: corner) }
        return path
    }
}

/// As cores do minimapa, resolvidas a partir do tema do app. Comparável: muda quando a paleta ou a aparência mudam.
nonisolated struct MinimapPalette: Equatable {
    /// A cor de um grupo: a base e, por cima, um véu (a cor da tag numa pasta).
    nonisolated struct Fill {
        let base: Color
        let wash: Color?
    }

    /// A espessura do contorno dos cartões, em pontos do minimapa.
    static let outlineWidth: CGFloat = 0.5

    let colorScheme: ColorScheme
    let paper: Color
    let folderBack: Color

    @MainActor
    init(colorScheme: ColorScheme) {
        self.colorScheme = colorScheme
        paper = Theme.paper
        folderBack = Theme.paperBack
    }

    /// Um contorno fino em todos os cartões: o papel claro sobre o vidro claro, ou o escuro sobre o escuro, não se distinguiria.
    var outline: Color { Color.primary.opacity(0.25) }

    @MainActor
    func fill(for style: MinimapCardStyle) -> Fill {
        switch style {
        case .media: Fill(base: Color.gray, wash: nil)
        case .paper: Fill(base: paper, wash: nil)
        case .sticky(let color): Fill(base: Theme.sticky(color), wash: nil)
        case .folder(let tag): Fill(base: folderBack, wash: tag.map { $0.color.opacity(Theme.tagWashBack) })
        case .neutral: Fill(base: Color.secondary.opacity(0.55), wash: nil)
        }
    }

    /// A cor da linha de um traço, como no mural: o preto vira a cor do texto no escuro e o marca-texto fica translúcido.
    @MainActor
    func inkColor(_ ink: InkColor, isHighlighter: Bool) -> Color {
        let color = InkStyle.color(ink, in: colorScheme)
        return isHighlighter ? color.opacity(InkStyle.highlighterOpacity) : color
    }
}
