import MuralKit
import SwiftUI

/// Como cada ferramenta pinta um traço, igual no mural, na capa e na imagem exportada.
///
/// - Lápis: linha fina e opaca, com pontas e quinas redondas.
/// - Marcador: a mesma linha, mais larga.
/// - Marca-texto: linha larga, com 35 % de opacidade e pontas retas, desenhada numa camada própria que se mistura com o que está
///   embaixo por multiplicação (`blendMode(.multiply)`), como a tinta de um marca-texto de verdade: o texto do cartão continua
///   legível embaixo. Por ser uma camada à parte, o marca-texto fica sempre embaixo do lápis e do marcador, mesmo desenhado
///   depois: ele destaca a escrita em vez de cobri-la.
///
/// A Reduzir Transparência não muda nada: a opacidade do marca-texto é parte do traço, não um efeito de vidro.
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

    static func color(_ ink: InkColor) -> Color {
        Color(
            .sRGB, red: Double(ink.red) / 255, green: Double(ink.green) / 255, blue: Double(ink.blue) / 255,
            opacity: Double(ink.alpha) / 255)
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

    /// Desenha os traços na ordem dada, cada um com o estilo da ferramenta. O marca-texto sai com a opacidade dele; a mistura por
    /// multiplicação é da view que contém o `Canvas` (ver `InkStyle`).
    static func draw(_ strokes: some Sequence<InkStroke>, in context: GraphicsContext) {
        for stroke in strokes {
            draw(path(for: stroke), tool: stroke.tool, width: stroke.width, color: color(stroke.color), in: context)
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
        let color: Color

        init(_ stroke: InkStroke) {
            self.stroke = stroke
            let box = InkGeometry.boundingRect(of: stroke)
            bounds =
                box.map {
                    CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
                        .insetBy(dx: -InkStyle.boundsSlack, dy: -InkStyle.boundsSlack)
                } ?? .null
            path = InkStyle.path(for: stroke)
            color = InkStyle.color(stroke.color)
        }
    }

    /// Os traços que cruzam `region`, na ordem do mural (o último fica por cima). `token` muda sempre que a lista muda: é o que
    /// a view compara para saber se precisa desenhar de novo.
    struct Visible {
        let token: UInt64
        let region: CGRect
        let entries: [Entry]
        let hasHighlighter: Bool
        let hasOpaque: Bool
    }

    /// Quanto da janela visível a região desenhada sobra para cada lado. O recorte (`renderViewport`) só é refeito quando a parte
    /// visível sai 25 % para fora dele (`CanvasRenderCulling.shouldUpdateViewport`); com 30 %, o que aparece na tela já está
    /// desenhado.
    static let overscan: CGFloat = 0.3

    private var ink: [InkStroke] = []
    private var entries: [UUID: Entry] = [:]
    private var inkVersion: UInt64 = 0
    private var lastVisible: Visible?
    private var nextToken: UInt64 = 0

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
        var visible: [Entry] = []
        var hasHighlighter = false
        var hasOpaque = false
        for stroke in self.ink {
            guard let entry = entries[stroke.id], entry.bounds.intersects(region) else { continue }
            visible.append(entry)
            if stroke.tool == .highlighter { hasHighlighter = true } else { hasOpaque = true }
        }
        let result = Visible(
            token: inkVersion, region: region, entries: visible, hasHighlighter: hasHighlighter, hasOpaque: hasOpaque)
        lastVisible = result
        return result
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
/// Desenha só os traços cuja caixa cruza a região visível com folga (`InkRenderCache.region(around:)`), num `Canvas` do tamanho
/// dessa região na tela, nunca do mural inteiro. Os traços que o apagador está encostando (`InkCanvasState.erasing`) somem na hora.
struct InkLayerView: View {
    let model: BoardModel
    /// O recorte visível do mural (`renderViewport`), em pontos do mural.
    let viewport: CGRect
    /// O zoom do canvas: a imagem da tinta é feita no tamanho da tela (`inkScreenResolution`).
    let zoom: CGFloat
    let cache: InkRenderCache
    let state: InkCanvasState

    var body: some View {
        let ink = model.board.ink
        if !ink.isEmpty, let region = InkRenderCache.region(around: viewport) {
            InkStrokesCanvas(visible: cache.visible(ink, in: region), zoom: zoom, hidden: state.erasing)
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
        frame(width: size.width * zoom, height: size.height * zoom, alignment: .topLeading)
            .scaleEffect(1 / zoom, anchor: .topLeading)
    }
}

/// Os traços visíveis desenhados de uma vez. Comparável pelo `token` da lista, pela região e pelos traços escondidos: um quadro de
/// rolagem ou um arrasto de cartão que não mudam nada disso não redesenham a tinta.
private struct InkStrokesCanvas: View, Equatable {
    let visible: InkRenderCache.Visible
    let zoom: CGFloat
    let hidden: Set<UUID>

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.visible.token == rhs.visible.token && lhs.visible.region == rhs.visible.region && lhs.zoom == rhs.zoom
            && lhs.hidden == rhs.hidden
    }

    var body: some View {
        let region = visible.region
        ZStack(alignment: .topLeading) {
            if visible.hasHighlighter {
                canvas(highlighters: true)
                    .blendMode(.multiply)
            }
            if visible.hasOpaque {
                canvas(highlighters: false)
            }
        }
        .inkScreenResolution(size: region.size, zoom: zoom)
        .offset(x: region.minX, y: region.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Um `Canvas` com o marca-texto ou com o resto. A origem dele é o canto da região e a unidade é o ponto da tela: o contexto
    /// volta para pontos do mural com o zoom e o deslocamento.
    private func canvas(highlighters: Bool) -> some View {
        let entries = visible.entries
        let hidden = hidden
        let origin = visible.region.origin
        let zoom = zoom
        return Canvas { context, _ in
            context.scaleBy(x: zoom, y: zoom)
            context.translateBy(x: -origin.x, y: -origin.y)
            for entry in entries where (entry.stroke.tool == .highlighter) == highlighters && !hidden.contains(entry.stroke.id) {
                InkStyle.draw(entry.path, tool: entry.stroke.tool, width: entry.stroke.width, color: entry.color, in: context)
            }
        }
    }
}

/// A tinta numa imagem fora do mural (a capa, a imagem exportada): todos os traços de uma vez, levados para o lugar e a escala
/// da imagem, com os mesmos estilos do mural. Ocupa o tamanho que recebe.
struct InkPictureLayer: View {
    let strokes: [InkStroke]
    /// Pontos da imagem por ponto do mural.
    let scale: CGFloat
    /// Onde a origem do mural, (0, 0), cai na imagem.
    let origin: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            if strokes.contains(where: { $0.tool == .highlighter }) {
                canvas(highlighters: true)
                    .blendMode(.multiply)
            }
            canvas(highlighters: false)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func canvas(highlighters: Bool) -> some View {
        let strokes = strokes
        let scale = scale
        let origin = origin
        return Canvas { context, _ in
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: scale, y: scale)
            InkStyle.draw(strokes.lazy.filter { ($0.tool == .highlighter) == highlighters }, in: context)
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
    /// A ferramenta mudou com o botão apertado: o resto do arrasto não desenha nem apaga, até o botão soltar (`endGesture`).
    @ObservationIgnored private(set) var isGestureInvalidated = false

    /// Esquece o desenho e a passada do apagador sem gravar nada: gesto cancelado ou ferramenta desligada no meio.
    func reset() {
        if !livePoints.isEmpty { livePoints = [] }
        if !erasing.isEmpty { erasing = [] }
        if eraserPointer != nil { eraserPointer = nil }
        lastEraserPoint = nil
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
