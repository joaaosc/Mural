import MuralKit
import SwiftUI

/// A camada que recebe o ponteiro enquanto uma ferramenta de desenho está ativa: cobre o mural inteiro (com a folga à esquerda e
/// acima da origem), por cima dos cartões, e transforma o arrasto em traço ou em apagar.
///
/// Os pontos chegam em pontos do mural, sem o zoom (`coordinateSpace` é o espaço do canvas, com a origem do mural em (0, 0)).
/// As distâncias que a pessoa sente na tela (o passo entre pontos, o alcance do apagador) são medidas na tela e convertidas
/// pelo zoom: com o mural ampliado o traço ganha mais detalhe, com o mural reduzido não acumula pontos que ninguém vê.
struct InkInputLayer: View {
    let mode: InkToolbox.Mode
    let color: InkColor
    let width: Double
    /// O alcance do apagador além da linha do traço, em pontos da tela.
    let eraserReach: Double
    let zoom: CGFloat
    let model: BoardModel
    /// O recorte visível do mural (`renderViewport`), para o apagador só olhar os traços que aparecem.
    let viewport: CGRect
    /// A folga à esquerda e acima da origem do mural, em pontos do mural: a camada a cobre também.
    let slack: CGFloat
    /// O tamanho do mural da origem até o fim, em pontos do mural.
    let contentSize: CGSize
    let cache: InkRenderCache
    let state: InkCanvasState
    let coordinateSpace: String
    let onAddStroke: (InkStroke) -> Void
    let onRemoveStrokes: (Set<UUID>) -> Void

    /// Distância mínima, na tela, entre dois pontos guardados do traço: menos que isso é tremor ou o ponteiro parado.
    static let pointSpacing: CGFloat = 1.5
    /// Tolerância da simplificação ao soltar, em pontos do mural: tira os pontos que não mudam o desenho, sem arredondar as quinas
    /// (a suavização é feita no desenho, depois).
    static let simplifyTolerance = 0.5

    /// O ponto mais à esquerda e acima onde um traço chega, em pontos do mural: a folga antes da origem que existe em qualquer
    /// zoom (`CanvasZoom.slack` na tela com o mural ampliado ao máximo). Com o mural reduzido a folga é maior, mas um traço
    /// gravado nela sairia da área que dá para rolar ao ampliar de novo.
    static let minimumCoordinate: CGFloat = -CanvasZoom.slack / CanvasZoom.range.upperBound
    /// O ponto mais à direita e abaixo: o mesmo teto dos cartões (`BoardLayout.maximumCoordinate`).
    static let maximumCoordinate = CGFloat(BoardLayout.maximumCoordinate)

    /// O ponto levado para dentro da área onde um traço pode ficar.
    static func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, minimumCoordinate), maximumCoordinate),
            y: min(max(point.y, minimumCoordinate), maximumCoordinate))
    }

    /// A distância mínima entre dois pontos guardados, em pontos do mural, no zoom dado: `pointSpacing` na tela.
    static func spacing(zoom: CGFloat) -> CGFloat {
        pointSpacing / max(zoom, 0.01)
    }

    /// O alcance do apagador em pontos do mural, no zoom dado: `reach` na tela.
    static func eraserRadius(reach: Double, zoom: CGFloat) -> CGFloat {
        reach / max(zoom, 0.01)
    }

    /// Os traços que o apagador encosta indo de `origin` a `point`, em passos menores que o alcance: um arrasto rápido não
    /// pula um traço fino entre dois eventos do ponteiro.
    static func strokesTouched(
        from origin: CGPoint, to point: CGPoint, radius: CGFloat, among candidates: [InkStroke]
    ) -> Set<UUID> {
        let length = hypot(point.x - origin.x, point.y - origin.y)
        let steps = max(1, Int((length / max(radius, 0.5)).rounded(.up)))
        var touched = Set<UUID>()
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let sample = BoardPoint(x: origin.x + (point.x - origin.x) * t, y: origin.y + (point.y - origin.y) * t)
            touched.formUnion(InkGeometry.strokes(near: sample, within: radius, among: candidates))
        }
        return touched
    }

    /// Volta sozinho a falso, inclusive quando o gesto é cancelado sem `onEnded`.
    @GestureState private var isTracking = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(.rect)
                .frame(width: contentSize.width + slack, height: contentSize.height + slack)
                .offset(x: -slack, y: -slack)
                .gesture(drag)
                .onContinuousHover(coordinateSpace: .named(coordinateSpace)) { phase in
                    guard mode == .erase else { return }
                    switch phase {
                    case .active(let point): state.eraserPointer = point
                    case .ended: state.eraserPointer = nil
                    }
                }
                // O cursor em cruz do macOS: o ponto exato onde a tinta cai.
                .pointerStyle(.rectSelection)
            InkLivePreview(
                mode: mode, color: color, width: width, eraserRadius: Self.eraserRadius(reach: eraserReach, zoom: zoom),
                zoom: zoom, state: state)
        }
        // Uma ferramenta desligada no meio do arrasto (Esc, menu) não deixa traço pela metade nem traços escondidos.
        .onDisappear {
            state.reset()
            state.endGesture()
        }
        // Trocada no meio do arrasto (tecla, menu, painel), a ferramenta nova só vale no próximo: o resto deste é ignorado, para
        // não virar um traço que começa no meio do caminho nem apagar com o que sobrou do gesto.
        .onChange(of: mode) { _, _ in
            if isTracking { state.invalidateGesture() } else { state.reset() }
        }
        .task(id: isTracking) {
            guard !isTracking else { return }
            // O `onEnded` grava antes desta limpeza; ela só sobra para o gesto cancelado sem `onEnded` (a janela perdeu o foco).
            await Task.yield()
            guard !Task.isCancelled, !isTracking else { return }
            if !state.livePoints.isEmpty { state.livePoints = [] }
            if !state.erasing.isEmpty { state.erasing = [] }
            state.lastEraserPoint = nil
            state.endGesture()
        }
        .accessibilityHidden(true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .updating($isTracking) { _, tracking, _ in tracking = true }
            .onChanged { value in
                // A ferramenta mudou com o botão apertado: o resto deste arrasto não desenha nem apaga.
                guard !state.isGestureInvalidated else { return }
                switch mode {
                case .draw: state.extendStroke(from: value.startLocation, to: value.location, zoom: zoom)
                case .erase: erase(from: value.startLocation, to: value.location)
                }
            }
            .onEnded { value in
                guard !state.isGestureInvalidated else {
                    state.endGesture()
                    return
                }
                switch mode {
                case .draw(let tool):
                    state.extendStroke(from: value.startLocation, to: value.location, zoom: zoom)
                    finishStroke(tool: tool)
                case .erase:
                    erase(from: value.startLocation, to: value.location)
                    finishErasing()
                }
            }
    }

    // MARK: Desenhar

    /// Soltar grava o traço: os pontos simplificados (o desenho suaviza depois), a cor, a largura e a ferramenta de agora.
    private func finishStroke(tool: InkTool) {
        let points = state.livePoints.map { BoardPoint(x: $0.x, y: $0.y) }
        state.livePoints = []
        guard !points.isEmpty else { return }
        let stroke = InkStroke(
            points: InkGeometry.simplified(points, tolerance: Self.simplifyTolerance), width: width, color: color, tool: tool)
        onAddStroke(stroke)
    }

    // MARK: Apagar

    /// Encosta o apagador no trecho do último ponto até `point` (`strokesTouched`).
    private func erase(from start: CGPoint, to point: CGPoint) {
        state.eraserPointer = point
        let radius = Self.eraserRadius(reach: eraserReach, zoom: zoom)
        let origin = lastEraserPoint ?? start
        lastEraserPoint = point
        guard let region = InkRenderCache.region(around: viewport) else { return }
        // Só os traços visíveis (o cache já os tem) e, deles, só os de caixa perto do trecho: o resto nem é medido.
        let segment = CGRect(
            x: min(origin.x, point.x), y: min(origin.y, point.y), width: abs(point.x - origin.x),
            height: abs(point.y - origin.y)
        ).insetBy(dx: -radius, dy: -radius)
        let candidates = cache.visible(model.board.ink, in: region).entries
            .filter { !state.erasing.contains($0.stroke.id) && $0.bounds.intersects(segment) }
            .map(\.stroke)
        guard !candidates.isEmpty else { return }
        let touched = Self.strokesTouched(from: origin, to: point, radius: radius, among: candidates)
        guard !touched.isSubset(of: state.erasing) else { return }
        state.erasing.formUnion(touched)
        HapticFeedback.playLight()
    }

    /// Soltar apaga de uma vez os traços encostados: uma entrada de desfazer por passada.
    private func finishErasing() {
        lastEraserPoint = nil
        let erased = state.erasing
        guard !erased.isEmpty else { return }
        onRemoveStrokes(erased)
        state.erasing = []
    }

    /// O último ponto onde o apagador encostou neste arrasto; guardado fora do `@State` porque só serve à conta do próximo trecho.
    private var lastEraserPoint: CGPoint? {
        get { state.lastEraserPoint }
        nonmutating set { state.lastEraserPoint = newValue }
    }
}

/// O traço em andamento e o círculo do apagador. Lê só o estado vivo: cada movimento do ponteiro redesenha esta view, pequena,
/// e não as camadas de tinta e de cartões.
private struct InkLivePreview: View {
    let mode: InkToolbox.Mode
    let color: InkColor
    let width: Double
    /// O alcance do apagador, em pontos do mural.
    let eraserRadius: CGFloat
    let zoom: CGFloat
    let state: InkCanvasState

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            if case .draw(let tool) = mode, !state.livePoints.isEmpty {
                liveStroke(tool: tool, points: state.livePoints)
            }
            if mode == .erase, let pointer = state.eraserPointer {
                Circle()
                    .fill(.gray.opacity(0.15))
                    .stroke(.gray, lineWidth: 1.5 / max(zoom, 0.01))
                    .frame(width: 2 * eraserRadius, height: 2 * eraserRadius)
                    .offset(x: pointer.x - eraserRadius, y: pointer.y - eraserRadius)
            }
        }
        .allowsHitTesting(false)
    }

    /// O traço como o ponteiro passou, num `Canvas` só do tamanho dele.
    @ViewBuilder
    private func liveStroke(tool: InkTool, points: [CGPoint]) -> some View {
        let box = Self.bounds(of: points).insetBy(dx: -width - 2, dy: -width - 2)
        let path = InkStyle.path(through: points)
        let shading = InkStyle.color(color, in: colorScheme)
        let zoom = max(zoom, 0.01)
        // Em pontos da tela, como a camada da tinta (`inkScreenResolution`): um traço longo com o mural reduzido não vira uma
        // imagem enorme.
        let canvas = Canvas { context, _ in
            context.scaleBy(x: zoom, y: zoom)
            context.translateBy(x: -box.minX, y: -box.minY)
            InkStyle.draw(path, tool: tool, width: width, color: shading, in: context)
        }
        .inkScreenResolution(size: box.size, zoom: zoom)
        .offset(x: box.minX, y: box.minY)
        if tool == .highlighter {
            canvas.blendMode(InkStyle.highlighterBlendMode(for: colorScheme))
        } else {
            canvas
        }
    }

    private static func bounds(of points: [CGPoint]) -> CGRect {
        var minX = CGFloat.infinity
        var minY = CGFloat.infinity
        var maxX = -CGFloat.infinity
        var maxY = -CGFloat.infinity
        for point in points {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
