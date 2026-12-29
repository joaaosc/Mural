import MuralKit
import SwiftUI

/// Página 1: mini-mural vivo onde a pessoa pode arrastar cartões, guardar na pasta, espiar o leque da pasta, ver a seta
/// acompanhar o movimento e alternar para desenhar à mão livre — tudo sobre um `BoardModel` real só em memória.
struct WelcomeBoardDemo: View {
    private enum InteractionMode: Equatable {
        case arrange, draw
    }

    @State private var content: WelcomeDemoContent
    @State private var mode: InteractionMode = .arrange
    @State private var area = CGSize(width: 760, height: 360)
    @State private var drag: Drag?
    @State private var hoveredFolder: UUID?
    @State private var hasArrived: Bool
    @State private var inkCache = InkRenderCache()
    @State private var inkState = InkCanvasState()
    @State private var penColor = WelcomeDemoContentFactory.adaptivePenColor(colorScheme: .light, contrast: .standard)
    @GestureState private var isDragging = false
    @GestureState private var liveStrokePoints: [CGPoint] = []
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// O espaço de coordenadas em que o arrasto e o traço são medidos.
    private static let space = "welcome-board"
    static let topClearance: Double = 46
    static let bottomClearance: Double = 60
    static let horizontalMargin: Double = 12

    private struct Drag {
        let id: UUID
        var translation: CGSize
        var tracker: FolderDropTracker
    }

    init() {
        let content = WelcomeDemoContentFactory.workspaceContent()
        _content = State(initialValue: content)
        _hasArrived = State(initialValue: content.arrivalID == nil)
    }

    var body: some View {
        board
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
            .background {
                WelcomeStageBackdrop()
                WelcomePenColorObserver { newColor in
                    updatePenColor(to: newColor)
                }
            }
            .overlay { WelcomeStageBlend(height: 56).allowsHitTesting(false) }
            .overlay(alignment: .bottom) {
                modePill
                    .padding(.bottom, 14)
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                area = $0
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: hoveredFolder)
            // A chegada da nota adesiva: pouco depois de a página abrir.
            .task {
                guard !hasArrived else { return }
                do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.48, bounce: 0.24)) {
                    hasArrived = true
                }
            }
            // Um arrasto cancelado não chama `onEnded`: o cartão não pode ficar solto no ar.
            .task(id: isDragging) {
                guard !isDragging else { return }
                await Task.yield()
                guard !Task.isCancelled, !isDragging else { return }
                drag = nil
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(content.summary)
    }

    // MARK: Mural

    private var board: some View {
        let model = content.model
        let lines = connectorLines(in: model)
        return ZStack(alignment: .topLeading) {
            if !lines.isEmpty {
                ConnectorLayer(
                    lines: lines, viewport: CGRect(origin: .zero, size: area), zoom: 1, actions: nil,
                    title: { model.item(id: $0)?.title ?? "" }
                )
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            ForEach(Array(content.model.rootItems.enumerated()), id: \.element.id) { index, item in
                card(item, index: index)
            }
            if !model.board.ink.isEmpty {
                InkLayerView(model: model, viewport: CGRect(origin: .zero, size: area), zoom: 1, cache: inkCache, state: inkState)
                    .allowsHitTesting(false)
                    .zIndex(50)
            }
            if !liveStrokePoints.isEmpty {
                liveInkCanvas
                    .allowsHitTesting(false)
                    .zIndex(55)
            }
            if mode == .draw {
                Color.clear
                    .contentShape(.rect)
                    .gesture(drawGesture)
                    .zIndex(150)
                    .accessibilityLabel("Área para desenhar à mão livre")
            }
            peek(in: model)
        }
    }

    private var liveInkCanvas: some View {
        let points = liveStrokePoints
        let scheme = colorScheme
        let currentPenColor = penColor
        return Canvas { context, _ in
            InkStyle.draw(
                InkStyle.path(through: points), tool: .pen, width: 3,
                color: InkStyle.color(currentPenColor, in: scheme), in: context)
        }
    }

    private func card(_ item: BoardItem, index: Int) -> some View {
        let size = BoardLayout.size(of: item)
        let origin = displayedOrigin(of: item)
        let isShown = hasArrived || item.id != content.arrivalID
        let canFileIntoFolder =
            mode == .arrange && item.kind != .folder && content.folderID.flatMap { content.model.item(id: $0) } != nil
        // A escala e a opacidade acontecem no centro do próprio cartão ANTES do `.offset`, para ele surgir exatamente no lugar
        // sobre o sublinhado sem deslizar por cima dos cartões vizinhos.
        return CardButton(
            item: item, model: content.model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false),
            onOpen: {}, onNudge: mode == .arrange ? { id, delta in nudge(id, by: delta) } : nil, allowsContextMenu: false
        )
        .frame(width: size.width, height: size.height)
        .dropTargetHighlight(highlight(for: item))
        .onHover { inside in hoverChanged(item, inside: inside) }
        .scaleEffect(isShown || reduceMotion ? 1 : 0.72)
        .opacity(isShown ? 1 : 0)
        .offset(x: origin.x, y: origin.y)
        .zIndex(drag?.id == item.id ? 100 : Double(index))
        .allowsHitTesting(mode == .arrange && isShown)
        .accessibilityHidden(mode == .draw)
        .accessibilityActions {
            if canFileIntoFolder, let folderID = content.folderID {
                Button("Mover para a Pasta") {
                    fileIntoFolder(item.id, folderID: folderID)
                }
            }
        }
        .highPriorityGesture(moveGesture(for: item), isEnabled: mode == .arrange && isShown)
    }

    @ViewBuilder
    private func peek(in model: BoardModel) -> some View {
        if mode == .arrange, let hoveredFolder, drag == nil, let folder = model.item(id: hoveredFolder) {
            let children = model.children(of: hoveredFolder)
            let origin = Self.peekOrigin(for: folder, children: children, in: area)
            WelcomeFolderPeek(children: children, model: model)
                .offset(x: origin.x, y: origin.y)
                .zIndex(200)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    /// Calcula a posição da prévia da pasta mantendo-a fora da própria pasta (abre à esquerda quando não cabe à direita)
    /// e sempre acima da barra flutuante inferior.
    static func peekOrigin(for folder: BoardItem, children: [BoardItem], in area: CGSize) -> CGPoint {
        let size = BoardLayout.size(of: folder)
        let width = WelcomeFolderPeek.width(of: children)
        let height = WelcomeFolderPeek.height(of: children)
        let gap: CGFloat = 12
        let rightX = CGFloat(folder.position.x + size.width) + FolderCard.fanReach + gap
        let leftX = CGFloat(folder.position.x) - width - gap
        let x: CGFloat
        if rightX + width <= area.width - horizontalMargin {
            x = rightX
        } else if leftX >= horizontalMargin {
            x = leftX
        } else {
            x = min(max(rightX, horizontalMargin), max(area.width - width - horizontalMargin, horizontalMargin))
        }
        let minY = CGFloat(topClearance) + 4
        let maxY = max(area.height - CGFloat(bottomClearance) - height - 8, minY)
        let y = min(max(CGFloat(folder.position.y), minY), maxY)
        return CGPoint(x: x, y: y)
    }

    // MARK: Pílula flutuante em Liquid Glass

    private var canReset: Bool {
        let hasUserInk = content.model.board.ink.count > content.initialStrokeCount
        let hasFiledCards = content.model.rootItems.count < 3
        return hasUserInk || hasFiledCards
    }

    private var modePill: some View {
        HStack(spacing: 3) {
            WelcomeGlassSegmentButton(
                title: "Mover", systemImage: "cursorarrow", isSelected: mode == .arrange,
                accessibilityIdentifier: "welcome-mode-arrange"
            ) {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { mode = .arrange }
            }
            WelcomeGlassSegmentButton(
                title: "Desenhar", systemImage: "pencil.tip", isSelected: mode == .draw,
                accessibilityIdentifier: "welcome-mode-draw"
            ) {
                hoveredFolder = nil
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { mode = .draw }
            }
            if canReset {
                Divider().frame(height: 14).padding(.horizontal, 2)
                Button {
                    resetDemo()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(contrast == .increased ? .primary : .secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Restaurar demonstração")
                .accessibilityIdentifier("welcome-board-reset")
                .help("Restaurar os cartões e apagar traços")
            }
        }
        .welcomeGlassPill(accessibilityIdentifier: "welcome-board-controls")
    }

    private func resetDemo() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            content = WelcomeDemoContentFactory.workspaceContent(penColor: penColor)
            hasArrived = true
            drag = nil
            hoveredFolder = nil
            inkCache = InkRenderCache()
        }
    }

    private func updatePenColor(to newColor: InkColor) {
        let oldColor = penColor
        penColor = newColor
        // Reaplica a nova cor adaptativa aos traços existentes da demonstração que ainda usavam a cor anterior.
        let strokes = content.model.board.ink
        guard strokes.contains(where: { $0.color != newColor && ($0.color == oldColor || strokes.count == content.initialStrokeCount) })
        else { return }
        content.model.removeStrokes(ids: Set(strokes.map(\.id)))
        for stroke in strokes {
            let recolored = InkStroke(
                id: stroke.id, points: stroke.points, width: stroke.width,
                color: stroke.color == oldColor || strokes.count == content.initialStrokeCount ? newColor : stroke.color,
                tool: stroke.tool)
            content.model.addStroke(recolored)
        }
        inkCache = InkRenderCache()
    }

    // MARK: Geometria

    private func displayedOrigin(of item: BoardItem) -> CGPoint {
        guard drag?.id == item.id, let translation = drag?.translation else {
            return CGPoint(x: item.position.x, y: item.position.y)
        }
        let target = clamped(CGPoint(x: item.position.x + translation.width, y: item.position.y + translation.height), for: item)
        return CGPoint(x: target.x, y: target.y)
    }

    static func clampedOrigin(_ point: CGPoint, for item: BoardItem, in area: CGSize) -> BoardPoint {
        let size = BoardLayout.size(of: item)
        let reach = item.kind == .folder ? Double(FolderCard.fanReach) : 0
        let x = min(max(point.x, horizontalMargin), max(Double(area.width) - size.width - reach - horizontalMargin, horizontalMargin))
        let maxY = max(Double(area.height) - size.height - bottomClearance, topClearance)
        let y = min(max(point.y, topClearance), maxY)
        return BoardPoint(x: x, y: y)
    }

    static func clampedInkPoint(_ point: CGPoint, in area: CGSize) -> CGPoint {
        let maxX = max(Double(area.width) - horizontalMargin, horizontalMargin)
        let maxY = max(Double(area.height) - bottomClearance, topClearance)
        return CGPoint(
            x: min(max(Double(point.x), horizontalMargin), maxX),
            y: min(max(Double(point.y), topClearance), maxY))
    }

    private func clamped(_ point: CGPoint, for item: BoardItem) -> BoardPoint {
        Self.clampedOrigin(point, for: item, in: area)
    }

    private func folderID(at point: CGPoint, excluding id: UUID) -> UUID? {
        content.model.rootItems.last { item in
            guard item.kind == .folder, item.id != id else { return false }
            let size = BoardLayout.size(of: item)
            return CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height).contains(point)
        }?.id
    }

    private func connectorLines(in model: BoardModel) -> [ConnectorGeometry.Line] {
        let board = model.board
        guard !board.connectors.isEmpty else { return [] }
        let resolved = ConnectorGeometry.resolve(board.connectors, rootIDs: ConnectorGeometry.rootIDs(of: board.items))
        return ConnectorGeometry.lines(for: resolved) { id in
            guard let item = model.item(id: id), item.parentID == nil else { return nil }
            let size = BoardLayout.size(of: item)
            let origin = displayedOrigin(of: item)
            return CGRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
        }
    }

    // MARK: Gestos (arrasto e tinta)

    private func moveGesture(for item: BoardItem) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                var current =
                    drag.flatMap { $0.id == item.id ? $0 : nil }
                    ?? Drag(
                        id: item.id, translation: .zero,
                        tracker: FolderDropTracker(startFolder: folderID(at: value.startLocation, excluding: item.id)))
                current.translation = value.translation
                if item.kind != .folder {
                    current.tracker.update(folderUnderPointer: folderID(at: value.location, excluding: item.id))
                }
                drag = current
                hoveredFolder = nil
            }
            .onEnded { value in finishDrag(of: item, at: value.location, translation: value.translation) }
    }

    private var drawGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .updating($liveStrokePoints) { value, points, _ in
                let clampedPoint = Self.clampedInkPoint(value.location, in: area)
                if points.isEmpty {
                    points = [clampedPoint]
                } else if let last = points.last, hypot(clampedPoint.x - last.x, clampedPoint.y - last.y) >= 2 {
                    points.append(clampedPoint)
                }
            }
            .onEnded { value in
                let raw = liveStrokePoints.isEmpty ? [Self.clampedInkPoint(value.location, in: area)] : liveStrokePoints
                let boardPoints = raw.map { BoardPoint(x: $0.x, y: $0.y) }
                let simplified = InkGeometry.simplified(boardPoints, tolerance: 0.9)
                let stroke = InkStroke(
                    points: simplified.isEmpty ? boardPoints : simplified, width: 3, color: penColor, tool: .pen)
                content.model.addStroke(stroke)
            }
    }

    private func finishDrag(of item: BoardItem, at location: CGPoint, translation: CGSize) {
        guard var final = drag, final.id == item.id else { return }
        if item.kind != .folder {
            final.tracker.update(folderUnderPointer: folderID(at: location, excluding: item.id))
            if let destination = final.tracker.target {
                fileIntoFolder(item.id, folderID: destination)
                return
            }
        }
        let target = clamped(CGPoint(x: item.position.x + translation.width, y: item.position.y + translation.height), for: item)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            content.model.move(item.id, to: target)
            drag = nil
        }
    }

    private func fileIntoFolder(_ itemID: UUID, folderID: UUID) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.3)) {
            content.model.moveIntoFolder(itemID, folderID: folderID)
            drag = nil
            hoveredFolder = nil
        }
    }

    /// Mover sem arrastar, para quem usa VoiceOver ou o teclado (as ações "Mover" do cartão).
    private func nudge(_ id: UUID, by delta: CGSize) {
        guard let item = content.model.item(id: id), item.parentID == nil else { return }
        let target = clamped(CGPoint(x: item.position.x + delta.width, y: item.position.y + delta.height), for: item)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { content.model.move(id, to: target) }
    }

    private func hoverChanged(_ item: BoardItem, inside: Bool) {
        guard mode == .arrange, item.kind == .folder else { return }
        if inside {
            if drag == nil { hoveredFolder = item.id }
        } else if hoveredFolder == item.id {
            hoveredFolder = nil
        }
    }

    private func highlight(for item: BoardItem) -> DropHighlightState {
        item.kind == .folder && drag?.tracker.target == item.id ? .armed : .none
    }
}

/// View-folha invisível que observa paleta ativa, modo claro/escuro e contraste para recalcular a cor da caneta
/// sem fazer o corpo inteiro do mural de demonstração depender de `ThemeStore`.
private struct WelcomePenColorObserver: View {
    let onChange: (InkColor) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let store = ThemeStore.shared
        let _ = store.customRecipe
        let resolved = WelcomeDemoContentFactory.adaptivePenColor(
            for: store.palette, colorScheme: colorScheme, contrast: contrast)
        Color.clear
            .onChange(of: resolved, initial: true) { _, newColor in
                onChange(newColor)
            }
    }
}
