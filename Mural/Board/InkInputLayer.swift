import AppKit
import MuralKit
import SwiftUI

/// A camada que recebe o ponteiro enquanto uma ferramenta de desenho está ativa: cobre o mural inteiro (com a folga à esquerda e
/// acima da origem), por cima dos cartões, e transforma o arrasto em traço ou em apagar.
///
/// Os pontos chegam em pontos do mural, sem o zoom (`coordinateSpace` é o espaço do canvas, com a origem do mural em (0, 0)).
/// As distâncias que a pessoa sente na tela (o passo entre pontos, o alcance do apagador, o tamanho das alças) são medidas na
/// tela e convertidas pelo zoom: com o mural ampliado o traço ganha mais detalhe, com o mural reduzido não acumula pontos que
/// ninguém vê.
///
/// Uma forma solta vai para as alças (`InkToolbox.pendingShape`), ainda fora do mural. O primeiro movimento de cada arrasto
/// decide o que ele faz: perto de uma alça, a move; longe, conclui a forma nas alças e começa outra. O toque nas alças é
/// geométrico, dentro do gesto, sem views para o SwiftUI testar.
struct InkInputLayer: View {
    let mode: InkToolbox.Mode
    let color: InkColor
    let width: Double
    /// O estilo das formas: a última ferramenta de desenho (`InkToolbox.strokeTool`).
    let shapeTool: InkTool
    /// A caixa de ferramentas da janela, dona da forma nas alças.
    let ink: InkToolbox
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

    /// O ponto mais à esquerda e acima onde um traço chega, em pontos do mural: o mesmo limite dos cartões
    /// (`BoardLayout.minimumCoordinate`, a folga antes da origem que existe em qualquer zoom).
    static let minimumCoordinate = CGFloat(BoardLayout.minimumCoordinate)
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

    /// Até onde, na tela, o arrasto pega uma alça: um pouco além do círculo dela, que é pequeno para o ponteiro.
    static let handleReach: CGFloat = 12
    /// O diâmetro do círculo de uma alça, na tela.
    static let handleDiameter: CGFloat = 10
    /// O menor trecho que Return acrescenta à curva, na tela: as alças dele (a ⅓ e a ⅔) ficam a 24 pt uma da outra e da ponta,
    /// o dobro do alcance da pegada, e cada uma dá para pegar sozinha.
    static let curveContinuationMinimum: CGFloat = 72

    /// O alcance da pegada de uma alça em pontos do mural, no zoom dado: `handleReach` na tela em qualquer zoom.
    static func handleRadius(zoom: CGFloat) -> CGFloat {
        handleReach / max(zoom, 0.01)
    }

    /// Os pontos da forma arrastada de `start` a `end`, prontos para o traço (sem simplificar). Com `constrained` (Shift), o
    /// retângulo vira quadrado, a elipse vira círculo, e a linha, a seta e a corda da curva param em ângulos de 45°. A curva
    /// sai reta: ela se curva depois, pelas alças.
    static func shapePoints(
        _ kind: InkShapes.Kind, from start: BoardPoint, to end: BoardPoint, constrained: Bool, width: Double
    ) -> [BoardPoint] {
        InkShapes.Draft(kind, from: start, to: end, constrained: constrained)
            .points(arrowHeadLength: PendingInkShape.arrowHeadLength(width: width))
    }

    /// Os traços que o apagador encosta indo de `origin` a `point`, em passos menores que o alcance: um arrasto rápido não
    /// pula um traço fino entre dois eventos do ponteiro.
    static func strokesTouched(
        from origin: CGPoint, to point: CGPoint, radius: CGFloat, among candidates: [InkStroke]
    ) -> Set<UUID> {
        let length = hypot(point.x - origin.x, point.y - origin.y)
        guard length.isFinite, radius.isFinite, radius >= 0 else { return [] }
        let steps = max(1, Int(min((length / max(radius, 0.5)).rounded(.up), 100_000)))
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
                    switch mode {
                    case .erase:
                        switch phase {
                        case .active(let point): state.eraserPointer = point
                        case .ended: state.eraserPointer = nil
                        }
                    case .shape: hoverHandles(phase)
                    case .draw, .connect: break
                    }
                }
                .pointerStyle(pointerStyle)
            InkLivePreview(
                mode: mode, color: color, width: width, shapeTool: shapeTool, ink: ink,
                eraserRadius: Self.eraserRadius(reach: eraserReach, zoom: zoom), zoom: zoom, state: state)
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
        // A forma saiu das alças (Return, Esc, ⌫, desfazer): o ponteiro parado em cima de onde estava uma alça volta à cruz.
        .onChange(of: ink.hasPendingShape) { _, hasPendingShape in
            if !hasPendingShape, state.handlePointer == .over { state.handlePointer = .none }
        }
        .task(id: isTracking) {
            guard !isTracking else { return }
            // O `onEnded` grava antes desta limpeza; ela só sobra para o gesto cancelado sem `onEnded` (a janela perdeu o foco).
            await Task.yield()
            guard !Task.isCancelled, !isTracking else { return }
            if !state.livePoints.isEmpty { state.livePoints = [] }
            if !state.erasing.isEmpty { state.erasing = [] }
            state.lastEraserPoint = nil
            // Arrasto de alça cancelado: a alça volta para onde estava. A forma nova cancelada já sumiu com os pontos vivos.
            if case .handle(_, let id, _, let origin)? = state.shapeDrag { ink.updatePendingShape(id, to: origin) }
            if state.handlePointer == .dragging { state.handlePointer = .none }
            state.shapeDrag = nil
            state.shapeDraft = nil
            state.shapeConstrained = false
            state.endGesture()
        }
        .accessibilityHidden(true)
    }

    /// A mão de pegar sobre uma alça (fechada enquanto a arrasta); fora delas, a cruz do macOS, o ponto exato onde a tinta cai.
    private var pointerStyle: PointerStyle {
        switch state.handlePointer {
        case .none: .rectSelection
        case .over: .grabIdle
        case .dragging: .grabActive
        }
    }

    /// Marca se o ponteiro está sobre uma alça da forma nas alças. O estado só muda ao entrar ou sair de uma: o corpo da camada
    /// não é refeito a cada movimento do ponteiro.
    private func hoverHandles(_ phase: HoverPhase) {
        guard state.handlePointer != .dragging else { return }
        var isOverHandle = false
        if case .active(let point) = phase, let pending = ink.pendingShape {
            let reach = Self.handleRadius(zoom: zoom)
            isOverHandle = pending.draft.handle(near: BoardPoint(x: point.x, y: point.y), within: reach) != nil
        }
        let pointer: InkCanvasState.HandlePointer = isOverHandle ? .over : .none
        if state.handlePointer != pointer { state.handlePointer = pointer }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .updating($isTracking) { _, tracking, _ in tracking = true }
            .onChanged { value in
                // A ferramenta mudou com o botão apertado: o resto deste arrasto não desenha nem apaga.
                guard !state.isGestureInvalidated else { return }
                // O Shift vale como estava no último movimento, em todas as ferramentas: soltá-lo um instante antes do botão não
                // muda a forma que a prévia mostrou nem desliga a ferramenta mantida.
                state.shapeConstrained = NSEvent.modifierFlags.contains(.shift)
                switch mode {
                case .draw: state.extendStroke(from: value.startLocation, to: value.location, zoom: zoom)
                case .shape(let kind):
                    dragShape(kind, value)
                case .erase: erase(from: value.startLocation, to: value.location)
                // Ligar cartões tem camada própria (`ConnectorInputLayer`): esta nem aparece com essa ferramenta.
                case .connect: break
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
                    let keepsTool = state.shapeConstrained
                    state.shapeConstrained = false
                    if finishStroke(tool: tool) { ink.finishGesture(keepingTool: keepsTool) }
                case .shape(let kind):
                    dragShape(kind, value)
                    finishShape()
                case .erase:
                    erase(from: value.startLocation, to: value.location)
                    let keepsTool = state.shapeConstrained
                    state.shapeConstrained = false
                    if finishErasing() { ink.finishGesture(keepingTool: keepsTool) }
                case .connect:
                    state.endGesture()
                }
            }
    }

    // MARK: Desenhar

    /// Soltar grava o traço: os pontos simplificados (o desenho suaviza depois), a cor, a largura e a ferramenta de agora.
    /// - Returns: se o traço entrou no mural; recusado (teto de traços, sem permissão) ele não conta como gesto feito.
    private func finishStroke(tool: InkTool) -> Bool {
        let points = state.livePoints.map { BoardPoint(x: $0.x, y: $0.y) }
        state.livePoints = []
        guard !points.isEmpty else { return false }
        let stroke = InkStroke(
            points: InkGeometry.simplified(points, tolerance: Self.simplifyTolerance), width: width, color: color, tool: tool)
        let before = model.board.ink.count
        onAddStroke(stroke)
        return model.board.ink.count > before
    }

    // MARK: Formas

    /// Um movimento do arrasto com uma forma. O primeiro decide o que o arrasto faz (`shapeDragTarget`); os outros movem a alça
    /// pega, sempre a partir da forma como estava no começo do arrasto, ou refazem a forma nova até o ponteiro.
    private func dragShape(_ kind: InkShapes.Kind, _ value: DragGesture.Value) {
        if state.shapeDrag == nil { state.shapeDrag = shapeDragTarget(at: value.startLocation) }
        switch state.shapeDrag {
        case .handle(let handle, let id, let offset, let origin)?:
            let target = Self.clamped(CGPoint(x: value.location.x + offset.width, y: value.location.y + offset.height))
            let moved = origin.moving(handle, to: BoardPoint(x: target.x, y: target.y), constrained: state.shapeConstrained)
            ink.updatePendingShape(id, to: moved)
        case .newShape?, nil:
            previewShape(kind, from: value.startLocation, to: value.location)
        }
    }

    /// O primeiro movimento decide o arrasto. A até `handleReach` (na tela) de uma alça da forma nas alças, ele move a mais
    /// perto, guardando a distância da pegada ao centro dela. Longe de todas, conclui a forma nas alças e começa outra no ponto
    /// onde o botão desceu (com `minimumDistance` zero, nada do arrasto se perde): um clique sem arrasto, então, só conclui.
    private func shapeDragTarget(at location: CGPoint) -> InkCanvasState.ShapeDrag {
        guard let pending = ink.pendingShape else { return .newShape }
        let point = BoardPoint(x: location.x, y: location.y)
        if let handle = pending.draft.handle(near: point, within: Self.handleRadius(zoom: zoom)),
            let center = pending.draft.point(of: handle)
        {
            state.handlePointer = .dragging
            let offset = CGSize(width: center.x - location.x, height: center.y - location.y)
            return .handle(handle, id: pending.id, offset: offset, origin: pending.draft)
        }
        ink.concludePendingShape()
        return .newShape
    }

    /// Refaz a forma nova até o ponteiro: a prévia já é o traço que ela vira (`livePoints`).
    private func previewShape(_ kind: InkShapes.Kind, from start: CGPoint, to point: CGPoint) {
        let start = Self.clamped(start)
        let point = Self.clamped(point)
        let draft = InkShapes.Draft(
            kind, from: BoardPoint(x: start.x, y: start.y), to: BoardPoint(x: point.x, y: point.y),
            constrained: state.shapeConstrained)
        state.shapeDraft = draft
        // A ponta da seta, o canto do quadrado e a barriga da curva saem das pontas arrastadas e podem passar da área onde um
        // traço pode ficar: cada ponto volta para dentro dela (a normalização descartaria o ponto e torceria a aresta).
        state.livePoints = draft.points(arrowHeadLength: PendingInkShape.arrowHeadLength(width: width)).map {
            Self.clamped(CGPoint(x: $0.x, y: $0.y))
        }
    }

    /// Soltar a forma nova a leva para as alças, ainda fora do mural; ela vira traço ao ser concluída, com os pontos densos
    /// como estão (simplificar tiraria os pontos das arestas, e a suavização do desenho arredondaria as quinas). Um clique não
    /// vira forma. O arrasto de uma alça já deixou a forma onde ela parou.
    private func finishShape() {
        let drag = state.shapeDrag
        let draft = state.shapeDraft
        let keepsTool = state.shapeConstrained
        let isShape = state.livePoints.count > 1
        state.livePoints = []
        state.shapeDrag = nil
        state.shapeDraft = nil
        state.shapeConstrained = false
        switch drag {
        case .handle?:
            // A alça veio junto com o ponteiro; se a forma saiu das alças no meio do arrasto (Return, ⌘Z), não há mais alça ali.
            if state.handlePointer == .dragging { state.handlePointer = ink.hasPendingShape ? .over : .none }
        case .newShape?, nil:
            guard let draft, isShape else { return }
            ink.beginPendingShape(draft, keepsTool: keepsTool)
            // Quem não vê não sabe que a forma ficou esperando ajuste: o VoiceOver avisa.
            let announcement =
                draft.kind == .curve ? InkWording.pendingCurveAnnouncement : InkWording.pendingShapeAnnouncement
            AccessibilityNotification.Announcement(announcement).post()
        }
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
    /// - Returns: se algum traço foi apagado; passada sem encostar em nada não conta como gesto feito.
    private func finishErasing() -> Bool {
        lastEraserPoint = nil
        let erased = state.erasing
        guard !erased.isEmpty else { return false }
        onRemoveStrokes(erased)
        state.erasing = []
        return true
    }

    /// O último ponto onde o apagador encostou neste arrasto; guardado fora do `@State` porque só serve à conta do próximo trecho.
    private var lastEraserPoint: CGPoint? {
        get { state.lastEraserPoint }
        nonmutating set { state.lastEraserPoint = newValue }
    }
}

/// O traço em andamento, a forma nas alças e o círculo do apagador. Lê só o estado vivo: cada movimento do ponteiro redesenha
/// esta view, pequena, e não as camadas de tinta e de cartões.
private struct InkLivePreview: View {
    let mode: InkToolbox.Mode
    let color: InkColor
    let width: Double
    let shapeTool: InkTool
    let ink: InkToolbox
    /// O alcance do apagador, em pontos do mural.
    let eraserRadius: CGFloat
    let zoom: CGFloat
    let state: InkCanvasState

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            if case .draw(let tool) = mode, !state.livePoints.isEmpty {
                liveStroke(tool: tool, color: color, width: width, points: state.livePoints)
            } else if case .shape = mode, !state.livePoints.isEmpty {
                liveStroke(tool: shapeTool, color: color, width: width, points: state.livePoints)
            } else if case .shape = mode, let pending = ink.pendingShape {
                // A forma nas alças ainda não está no mural: aparece aqui, com o estilo de quando foi solta, e as alças por cima.
                let points = pending.points.map { CGPoint(x: $0.x, y: $0.y) }
                liveStroke(tool: pending.tool, color: pending.color, width: pending.width, points: points)
                InkShapeHandles(draft: pending.draft, zoom: zoom)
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
    private func liveStroke(tool: InkTool, color: InkColor, width: Double, points: [CGPoint]) -> some View {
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

/// As alças da forma nas alças: círculos do mesmo tamanho na tela em qualquer zoom, brancos com a borda na cor de destaque; os
/// da curva são cheios na cor de destaque, para não se confundirem com as pontas (as junções da curva continuada são pontas).
/// Só desenho: o toque nelas é medido no gesto.
private struct InkShapeHandles: View {
    let draft: InkShapes.Draft
    let zoom: CGFloat

    var body: some View {
        let zoom = max(zoom, 0.01)
        let diameter = InkInputLayer.handleDiameter / zoom
        let border = 1.5 / zoom
        ForEach(draft.handles, id: \.handle) { entry in
            let isCurveHandle = entry.handle.isCurveHandle
            Circle()
                .fill(isCurveHandle ? Color.accentColor : Color.white)
                .stroke(isCurveHandle ? Color.white : Color.accentColor, lineWidth: border)
                .frame(width: diameter, height: diameter)
                .offset(x: entry.point.x - diameter / 2, y: entry.point.y - diameter / 2)
        }
    }
}
