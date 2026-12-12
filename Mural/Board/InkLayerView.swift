import MuralKit
import SwiftUI

/// Como cada ferramenta pinta um traço, igual no mural, na capa e na imagem exportada.
///
/// - Lápis: linha fina e opaca, com pontas e quinas redondas.
/// - Marcador: a mesma linha, mais larga.
/// - Marca-texto: linha larga, com 35 % de opacidade e pontas retas, desenhada numa camada própria que se mistura com o que está
///   embaixo (`highlighterBlendMode(for:)`), como a tinta de um marca-texto de verdade: o texto do cartão continua legível
///   embaixo. Por ser uma camada à parte, o marca-texto fica sempre embaixo do lápis e do marcador, mesmo desenhado depois: ele
///   destaca a escrita em vez de cobri-la.
///
/// Na aparência escura, a tinta "Preto" sai na cor do texto (branca), como no Notas: o arquivo guarda o preto, e é o desenho
/// que se adapta. A Reduzir Transparência não muda nada: a opacidade do marca-texto é parte do traço, não um efeito de vidro.
enum InkStyle {
    /// Opacidade do marca-texto, aplicada ao traço inteiro de uma vez (o traço que cruza a si mesmo não escurece no cruzamento).
    static let highlighterOpacity = 0.35
    /// Folga em volta da caixa de cada traço: a curva suavizada passa um pouco para fora dos pontos guardados nas quinas.
    static let boundsSlack = 2.0

    static func strokeStyle(for tool: InkTool, width: Double) -> StrokeStyle {
        switch tool {
        case .pen, .marker:
            StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        case .highlighter:
            StrokeStyle(lineWidth: width, lineCap: .square, lineJoin: .round)
        }
    }

    /// A cor gravada, como ela é: para o seletor de cores e para o que não depende da aparência.
    static func color(_ ink: InkColor) -> Color {
        Color(
            .sRGB, red: Double(ink.red) / 255, green: Double(ink.green) / 255, blue: Double(ink.blue) / 255,
            opacity: Double(ink.alpha) / 255)
    }

    /// A cor desenhada na aparência dada: o preto vira a cor do texto (preto no claro, branco no escuro); as outras ficam.
    static func color(_ ink: InkColor, in colorScheme: ColorScheme) -> Color {
        guard colorScheme == .dark, ink.red == 0, ink.green == 0, ink.blue == 0 else { return color(ink) }
        return Color(.sRGB, red: 1, green: 1, blue: 1, opacity: Double(ink.alpha) / 255)
    }

    /// Como a camada do marca-texto se mistura com o que está embaixo: por multiplicação no claro (escurece o papel, como a
    /// tinta de verdade) e de forma comum no escuro, só com a opacidade do traço. Multiplicar sobre o fundo escuro não
    /// deixaria cor nenhuma, e clarear ("tela") sumia sobre os post-its, que continuam claros no escuro: a mistura comum é a
    /// única que aparece tanto no fundo escuro quanto no papel claro.
    static func highlighterBlendMode(for colorScheme: ColorScheme) -> BlendMode {
        colorScheme == .dark ? .normal : .multiply
    }

    /// A linha que passa pelos pontos, na ordem. Um ponto só vira um pingo: uma linha de comprimento zero, que a ponta redonda
    /// (ou reta) desenha como um círculo (ou quadrado) da largura do traço.
    static func path(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: first)
        } else {
            path.addLines(points)
        }
        return path
    }

    /// O traço guardado, suavizado para o desenho (`InkGeometry.smoothed`): o mural guarda os pontos já simplificados, e a curva
    /// é refeita aqui, a cada ~2 pontos do mural.
    static func path(for stroke: InkStroke) -> Path {
        path(through: InkGeometry.smoothed(stroke.points).map { CGPoint(x: $0.x, y: $0.y) })
    }

    /// Desenha os traços na ordem dada, cada um com o estilo da ferramenta, na cor da aparência. O marca-texto sai com a
    /// opacidade dele; a mistura é da view que contém o `Canvas` (ver `InkStyle`).
    /// - Parameter minimumWidth: a largura mínima de cada traço, nas unidades do contexto: numa imagem muito reduzida, a linha
    ///   fina não some.
    static func draw(
        _ strokes: some Sequence<InkStroke>, in context: GraphicsContext, colorScheme: ColorScheme, minimumWidth: Double = 0
    ) {
        for stroke in strokes {
            draw(
                path(for: stroke), tool: stroke.tool, width: max(stroke.width, minimumWidth),
                color: color(stroke.color, in: colorScheme), in: context)
        }
    }

    static func draw(_ path: Path, tool: InkTool, width: Double, color: Color, in context: GraphicsContext) {
        var context = context
        if tool == .highlighter { context.opacity = highlighterOpacity }
        context.stroke(path, with: .color(color), style: strokeStyle(for: tool, width: width))
    }
}

/// Os caminhos já prontos dos traços do mural e quais deles cruzam a região desenhada agora.
///
/// Cada traço vira um `Path` uma vez só (suavizar centenas de pontos a cada quadro de rolagem custaria caro); o cache troca
/// só os traços que mudaram. Um traço não muda depois de desenhado, então o id basta como chave, e conferir o próprio traço
/// cobre um traço de mesmo id trocado por outro caminho (importação, iCloud). Como o culling dos cartões
/// (`CanvasRenderCulling`), o resultado da região é guardado até a tinta ou a região mudarem.
final class InkRenderCache {
    struct Entry {
        let stroke: InkStroke
        /// Caixa do traço com a largura e a folga da curva, em pontos do mural.
        let bounds: CGRect
        let path: Path

        init(_ stroke: InkStroke) {
            self.stroke = stroke
            let box = InkGeometry.boundingRect(of: stroke)
            bounds =
                box.map {
                    CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
                        .insetBy(dx: -InkStyle.boundsSlack, dy: -InkStyle.boundsSlack)
                } ?? .null
            path = InkStyle.path(for: stroke)
        }
    }

    /// Os traços que cruzam `region`, na ordem do mural (o último fica por cima). `token` muda sempre que a lista muda: é o que
    /// a view compara para saber se precisa desenhar de novo.
    struct Visible {
        let token: UInt64
        let region: CGRect
        let entries: [Entry]
        /// O pedaço da região que o marca-texto visível ocupa, em pontos inteiros do mural; `nil` sem marca-texto à vista.
        let highlighterRect: CGRect?
        /// O mesmo para o lápis e o marcador.
        let opaqueRect: CGRect?

        var hasHighlighter: Bool { highlighterRect != nil }
        var hasOpaque: Bool { opaqueRect != nil }
    }

    /// Quanto da janela visível a região desenhada sobra para cada lado: a mesma folga com que o recorte dos cartões
    /// (`renderViewport`) é refeito (`CanvasRenderCulling.shouldUpdateViewport` espera a parte visível sair 25 % para fora
    /// dele). Mais que isso seria imagem que nunca aparece.
    static let overscan: CGFloat = 0.25

    private var ink: [InkStroke] = []
    private var entries: [UUID: Entry] = [:]
    private var inkVersion: UInt64 = 0
    private var lastVisible: Visible?
    private var nextToken: UInt64 = 0
    /// Quantos caminhos foram feitos e quantas vezes a tinta foi percorrida atrás da região, desde o começo: os testes
    /// conferem que o cache não refaz o que já tem.
    private(set) var pathBuilds = 0
    private(set) var regionPasses = 0

    /// A região do mural que a camada de tinta cobre: o recorte visível mais a folga de `overscan`. `nil` antes da primeira
    /// medida da janela.
    static func region(around viewport: CGRect) -> CGRect? {
        guard !viewport.isEmpty, viewport.minX.isFinite, viewport.minY.isFinite, viewport.width.isFinite,
            viewport.height.isFinite
        else { return nil }
        return viewport.insetBy(dx: -viewport.width * overscan, dy: -viewport.height * overscan)
    }

    /// Os traços de `ink` que cruzam `region`. Com a mesma tinta (a comparação de listas com o mesmo armazenamento é imediata) e
    /// a mesma região, devolve o resultado anterior sem percorrer nada.
    func visible(_ ink: [InkStroke], in region: CGRect) -> Visible {
        update(ink)
        if let lastVisible, lastVisible.region == region, lastVisible.token == inkVersion {
            return lastVisible
        }
        regionPasses += 1
        var visible: [Entry] = []
        var highlighters = CGRect.null
        var opaque = CGRect.null
        for stroke in self.ink {
            guard let entry = entries[stroke.id], entry.bounds.intersects(region) else { continue }
            visible.append(entry)
            if stroke.tool == .highlighter {
                highlighters = highlighters.union(entry.bounds)
            } else {
                opaque = opaque.union(entry.bounds)
            }
        }
        let result = Visible(
            token: inkVersion, region: region, entries: visible,
            highlighterRect: Self.drawnRect(highlighters, in: region), opaqueRect: Self.drawnRect(opaque, in: region))
        lastVisible = result
        return result
    }

    /// Esquece todos os caminhos: o mural ficou sem tinta, e nada deles volta a ser usado.
    func removeAll() {
        guard !ink.isEmpty || !entries.isEmpty || lastVisible != nil else { return }
        ink = []
        entries = [:]
        lastVisible = nil
        nextToken &+= 1
        inkVersion = nextToken
    }

    /// Quantos caminhos o cache guarda agora.
    var cachedPathCount: Int { entries.count }

    /// A parte de `bounds` dentro de `region`, arredondada para pontos inteiros do mural (o desenho não muda de lugar por uma
    /// fração de ponto quando a caixa cresce); `nil` se não sobra nada.
    private static func drawnRect(_ bounds: CGRect, in region: CGRect) -> CGRect? {
        let clipped = bounds.intersection(region)
        guard !clipped.isNull, !clipped.isEmpty else { return nil }
        return clipped.integral
    }

    /// Troca os caminhos dos traços que mudaram; os que continuam iguais aproveitam o caminho já feito.
    private func update(_ ink: [InkStroke]) {
        guard ink != self.ink else { return }
        var next: [UUID: Entry] = [:]
        next.reserveCapacity(ink.count)
        for stroke in ink {
            if let existing = entries[stroke.id], existing.stroke == stroke {
                next[stroke.id] = existing
            } else {
                next[stroke.id] = Entry(stroke)
                pathBuilds += 1
            }
        }
        entries = next
        self.ink = ink
        nextToken &+= 1
        inkVersion = nextToken
    }
}

/// A tinta do mural, por cima dos cartões e dos textos livres, em pontos do mural (dentro do zoom do canvas: o traço acompanha a
/// ampliação como os cartões). Só desenha: o clique passa direto para o mural.
///
/// Desenha só os traços cuja caixa cruza a região visível com folga (`InkRenderCache.region(around:)`), cada camada (o
/// marca-texto; o lápis e o marcador) num `Canvas` do tamanho da parte da região que os traços dela ocupam, em pontos da tela,
/// nunca do mural inteiro. Os traços que o apagador está encostando (`InkCanvasState.erasing`) somem na hora.
struct InkLayerView: View {
    let model: BoardModel
    /// O recorte visível do mural (`renderViewport`), em pontos do mural.
    let viewport: CGRect
    /// O zoom do canvas: a imagem da tinta é feita no tamanho da tela (`inkScreenResolution`).
    let zoom: CGFloat
    let cache: InkRenderCache
    let state: InkCanvasState

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let ink = model.board.ink
        if !ink.isEmpty, let region = InkRenderCache.region(around: viewport) {
            InkStrokesCanvas(
                visible: cache.visible(ink, in: region), zoom: zoom, hidden: state.erasing, colorScheme: colorScheme
            )
            .equatable()
        }
    }
}

extension View {
    /// Faz o `Canvas` em pontos da tela, e não em pontos do mural, e o leva de volta ao tamanho de `size` (em pontos do mural)
    /// dentro do zoom do canvas.
    ///
    /// O `Canvas` vira uma imagem do tamanho que tem antes do zoom do canvas: em pontos do mural, com o mural reduzido a 40 % a
    /// região visível tem 2,5 vezes a largura e a altura da janela, e a imagem da tinta passava de 450 MB (medido). Em pontos da
    /// tela ela fica sempre do tamanho da região na janela, em qualquer zoom, e o traço sai nítido no zoom de agora. Quem desenha
    /// multiplica as contas por `zoom` (`GraphicsContext.scaleBy`).
    func inkScreenResolution(size: CGSize, zoom: CGFloat) -> some View {
        let safeZoom = max(zoom.isFinite ? zoom : 0.01, 0.01)
        return frame(width: size.width * safeZoom, height: size.height * safeZoom, alignment: .topLeading)
            .scaleEffect(1 / safeZoom, anchor: .topLeading)
    }
}

/// Os traços visíveis desenhados de uma vez. Comparável pelo `token` da lista, pela região, pelos traços escondidos e pela
/// aparência: um quadro de rolagem ou um arrasto de cartão que não mudam nada disso não redesenham a tinta.
private struct InkStrokesCanvas: View, Equatable {
    let visible: InkRenderCache.Visible
    let zoom: CGFloat
    let hidden: Set<UUID>
    let colorScheme: ColorScheme

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.visible.token == rhs.visible.token && lhs.visible.region == rhs.visible.region && lhs.zoom == rhs.zoom
            && lhs.hidden == rhs.hidden && lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Só existe a camada que tem traço à vista: um mural só com lápis não paga a imagem do marca-texto.
            if let rect = visible.highlighterRect {
                canvas(highlighters: true, rect: rect)
                    .blendMode(InkStyle.highlighterBlendMode(for: colorScheme))
            }
            if let rect = visible.opaqueRect {
                canvas(highlighters: false, rect: rect)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Um `Canvas` com o marca-texto ou com o resto, do tamanho de `rect` (pontos do mural). A origem dele é o canto de `rect`
    /// e a unidade é o ponto da tela: o contexto volta para pontos do mural com o zoom e o deslocamento.
    private func canvas(highlighters: Bool, rect: CGRect) -> some View {
        let entries = visible.entries
        let hidden = hidden
        let zoom = zoom
        let colorScheme = colorScheme
        return Canvas { context, _ in
            context.scaleBy(x: zoom, y: zoom)
            context.translateBy(x: -rect.minX, y: -rect.minY)
            for entry in entries where (entry.stroke.tool == .highlighter) == highlighters && !hidden.contains(entry.stroke.id) {
                InkStyle.draw(
                    entry.path, tool: entry.stroke.tool, width: entry.stroke.width,
                    color: InkStyle.color(entry.stroke.color, in: colorScheme), in: context)
            }
        }
        .inkScreenResolution(size: rect.size, zoom: zoom)
        .offset(x: rect.minX, y: rect.minY)
    }
}

/// A tinta numa imagem fora do mural (a capa, a imagem exportada): todos os traços de uma vez, levados para o lugar e a escala
/// da imagem, com os mesmos estilos do mural e na aparência do ambiente (a capa é sempre clara; a exportação segue quem pediu).
/// Ocupa o tamanho que recebe e só cria a camada que tem traço: um mural só com lápis não ganha a do marca-texto.
struct InkPictureLayer: View {
    let strokes: [InkStroke]
    /// Pontos da imagem por ponto do mural.
    let scale: CGFloat
    /// Onde a origem do mural, (0, 0), cai na imagem.
    let origin: CGPoint
    /// A largura mínima de um traço na imagem, em pontos da imagem: na capa, muito reduzida, a linha fina não some.
    var minimumLineWidth: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme

    /// As camadas que a imagem cria: a do marca-texto, se há marca-texto, e a do lápis e do marcador, se há algum dos dois.
    static func layers(for strokes: [InkStroke]) -> (highlighters: Bool, opaque: Bool) {
        (strokes.contains { $0.tool == .highlighter }, strokes.contains { $0.tool != .highlighter })
    }

    var body: some View {
        let layers = Self.layers(for: strokes)
        ZStack(alignment: .topLeading) {
            if layers.highlighters {
                canvas(highlighters: true)
                    .blendMode(InkStyle.highlighterBlendMode(for: colorScheme))
            }
            if layers.opaque {
                canvas(highlighters: false)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func canvas(highlighters: Bool) -> some View {
        let strokes = strokes
        let scale = scale
        let origin = origin
        let colorScheme = colorScheme
        // Em pontos do mural, como as larguras dos traços: o contexto é escalado depois.
        let minimumWidth = scale > 0 ? Double(minimumLineWidth / scale) : 0
        return Canvas { context, _ in
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: scale, y: scale)
            InkStyle.draw(
                strokes.lazy.filter { ($0.tool == .highlighter) == highlighters }, in: context, colorScheme: colorScheme,
                minimumWidth: minimumWidth)
        }
    }
}

/// O que o desenho em andamento tem de vivo, dividido entre a camada de captura (que escreve) e as camadas de tinta (que
/// leem). Fica fora das views para cada movimento do ponteiro redesenhar só o traço novo, e não o canvas inteiro.
@Observable
final class InkCanvasState {
    /// Pontos do traço em andamento, em pontos do mural, como o ponteiro passou.
    var livePoints: [CGPoint] = []
    /// Traços que o apagador já encostou no arrasto atual: somem da tela na hora e saem do mural ao soltar.
    var erasing: Set<UUID> = []
    /// O ponteiro com o apagador escolhido, em pontos do mural, para o círculo que mostra o alcance.
    var eraserPointer: CGPoint?
    /// O último ponto onde o apagador encostou no arrasto atual: o próximo trecho parte dele. Nenhuma view o mostra, então não
    /// é observado.
    @ObservationIgnored var lastEraserPoint: CGPoint?
    /// O Shift no último movimento do arrasto, de qualquer ferramenta (o soltar usa o mesmo, sem reler o teclado).
    @ObservationIgnored var shapeConstrained = false
    /// O que o arrasto de agora faz com uma forma, decidido no primeiro movimento; `nil` fora de um arrasto de forma.
    @ObservationIgnored var shapeDrag: ShapeDrag?
    /// A forma nova do arrasto de agora (a que `livePoints` mostra), que vai para as alças ao soltar.
    @ObservationIgnored var shapeDraft: InkShapes.Draft?
    /// O ponteiro sobre uma alça da forma nas alças, parado ou arrastando: o cursor vira a mão de pegar.
    var handlePointer = HandlePointer.none
    /// A ferramenta mudou com o botão apertado: o resto do arrasto não desenha nem apaga, até o botão soltar (`endGesture`).
    @ObservationIgnored private(set) var isGestureInvalidated = false

    /// O que um arrasto de forma faz.
    enum ShapeDrag {
        /// Desenha uma forma nova a partir de onde o botão desceu.
        case newShape
        /// Arrasta a alça `handle` da forma `id`, nas alças. `offset` vai da pegada ao centro da alça (a alça não pula para
        /// baixo do ponteiro) e `origin` é a forma no começo do arrasto: cada movimento parte dela, e o arrasto cancelado volta
        /// a ela.
        case handle(InkShapes.Draft.Handle, id: UUID, offset: CGSize, origin: InkShapes.Draft)
    }

    /// Onde o ponteiro está em relação às alças, para o cursor.
    enum HandlePointer {
        case none, over, dragging
    }

    /// Esquece o desenho e a passada do apagador sem gravar nada: gesto cancelado ou ferramenta desligada no meio.
    func reset() {
        if !livePoints.isEmpty { livePoints = [] }
        if !erasing.isEmpty { erasing = [] }
        if eraserPointer != nil { eraserPointer = nil }
        if handlePointer != .none { handlePointer = .none }
        lastEraserPoint = nil
        shapeConstrained = false
        shapeDrag = nil
        shapeDraft = nil
    }

    /// Esquece o arrasto em andamento e ignora o resto dele: a ferramenta foi trocada com o botão apertado.
    func invalidateGesture() {
        reset()
        isGestureInvalidated = true
    }

    /// O arrasto acabou (solto ou cancelado): o próximo vale de novo.
    func endGesture() {
        isGestureInvalidated = false
    }

    /// Leva o traço em andamento até `point`, em pontos do mural. O primeiro movimento começa em `start`; os seguintes só entram
    /// a `InkInputLayer.spacing(zoom:)` do último ponto, para o tremor e o ponteiro parado não acumularem pontos. Os pontos
    /// ficam dentro da área onde um traço pode ficar (`InkInputLayer.clamped`). Num arrasto invalidado, nada muda.
    func extendStroke(from start: CGPoint, to point: CGPoint, zoom: CGFloat) {
        guard !isGestureInvalidated else { return }
        let start = InkInputLayer.clamped(start)
        let point = InkInputLayer.clamped(point)
        guard let last = livePoints.last else {
            livePoints = start == point ? [start] : [start, point]
            return
        }
        guard hypot(point.x - last.x, point.y - last.y) >= InkInputLayer.spacing(zoom: zoom) else { return }
        livePoints.append(point)
    }
}
