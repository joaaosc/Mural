import MuralKit
import SwiftUI

/// Página 2: cartão de tabela real que alterna ao vivo entre grade de dados e gráficos nativos (barras, linha e pizza)
/// com Swift Charts, ligado a uma lista no mesmo mural — mostrando na prática que o Buvard trabalha com dados vivos.
struct WelcomeDataDemo: View {
    private enum DisplayMode: String, CaseIterable, Identifiable {
        case table, bar, line, pie

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .table: "Tabela"
            case .bar: "Barras"
            case .line: "Linha"
            case .pie: "Pizza"
            }
        }

        var symbol: String {
            switch self {
            case .table: "tablecells"
            case .bar: "chart.bar.fill"
            case .line: "chart.xyaxis.line"
            case .pie: "chart.pie.fill"
            }
        }

        var chartKind: TableSnapshot.Chart.Kind? {
            switch self {
            case .table: nil
            case .bar: .bar
            case .line: .line
            case .pie: .pie
            }
        }
    }

    @State private var content: WelcomeDataContent
    @State private var displayMode: DisplayMode = .bar
    @State private var area = CGSize(width: 760, height: 360)
    @State private var drag: Drag?
    @GestureState private var isDragging = false
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let space = "welcome-data-board"
    private static let topClearance: Double = 46
    private static let bottomClearance: Double = 60

    private struct Drag {
        let id: UUID
        var translation: CGSize
    }

    init() {
        _content = State(initialValue: WelcomeDemoContentFactory.dataContent())
    }

    var body: some View {
        board
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
            .background { WelcomeStageBackdrop() }
            .overlay { WelcomeStageBlend(height: 56).allowsHitTesting(false) }
            .overlay(alignment: .bottom) {
                modePicker
                    .padding(.bottom, 14)
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                area = $0
            }
            .task(id: isDragging) {
                guard !isDragging else { return }
                await Task.yield()
                guard !Task.isCancelled, !isDragging else { return }
                drag = nil
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(content.summary)
    }

    // MARK: Mural com tabela/gráfico e lista ligada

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
            }
            ForEach(Array(model.rootItems.enumerated()), id: \.element.id) { index, item in
                let size = BoardLayout.size(of: item)
                let origin = displayedOrigin(of: item)
                CardButton(
                    item: item, model: model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false),
                    onOpen: {}, onNudge: { id, delta in nudge(id, by: delta) }, allowsContextMenu: false
                )
                .frame(width: size.width, height: size.height)
                .offset(x: origin.x, y: origin.y)
                .zIndex(drag?.id == item.id ? 100 : Double(index))
                .highPriorityGesture(moveGesture(for: item))
            }
        }
    }

    // MARK: Controle flutuante em Liquid Glass

    private var modePicker: some View {
        HStack(spacing: 3) {
            ForEach(DisplayMode.allCases) { mode in
                WelcomeGlassSegmentButton(
                    title: mode.title, systemImage: mode.symbol, isSelected: displayMode == mode,
                    accessibilityIdentifier: "welcome-data-\(mode.rawValue)"
                ) {
                    apply(mode)
                }
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Modo de visualização da tabela")
        .accessibilityIdentifier("welcome-data-modes")
    }

    private func apply(_ mode: DisplayMode) {
        guard mode != displayMode else { return }
        let chart = mode.chartKind.map {
            TableSnapshot.Chart(kind: $0, category: 0, values: [1], title: content.chartTitle)
        }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
            if content.model.setChart(chart, isShown: chart != nil, for: content.tableID) {
                displayMode = mode
            }
        }
    }

    // MARK: Geometria e arrasto

    private func displayedOrigin(of item: BoardItem) -> CGPoint {
        guard drag?.id == item.id, let translation = drag?.translation else {
            return CGPoint(x: item.position.x, y: item.position.y)
        }
        let target = clamped(CGPoint(x: item.position.x + translation.width, y: item.position.y + translation.height), for: item)
        return CGPoint(x: target.x, y: target.y)
    }

    private func clamped(_ point: CGPoint, for item: BoardItem) -> BoardPoint {
        let size = BoardLayout.size(of: item)
        let x = min(max(point.x, 12), max(Double(area.width) - size.width - 12, 12))
        let maxY = max(Double(area.height) - size.height - Self.bottomClearance, Self.topClearance)
        let y = min(max(point.y, Self.topClearance), maxY)
        return BoardPoint(x: x, y: y)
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

    private func moveGesture(for item: BoardItem) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                drag = Drag(id: item.id, translation: value.translation)
            }
            .onEnded { value in
                let target = clamped(
                    CGPoint(x: item.position.x + value.translation.width, y: item.position.y + value.translation.height),
                    for: item)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    content.model.move(item.id, to: target)
                    drag = nil
                }
            }
    }

    private func nudge(_ id: UUID, by delta: CGSize) {
        guard let item = content.model.item(id: id), item.parentID == nil else { return }
        let target = clamped(CGPoint(x: item.position.x + delta.width, y: item.position.y + delta.height), for: item)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { content.model.move(id, to: target) }
    }
}
