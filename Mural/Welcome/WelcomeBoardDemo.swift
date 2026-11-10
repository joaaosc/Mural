import MuralKit
import SwiftUI

/// Um mini-mural que a pessoa pode mexer: cartões, pasta, ligação e tinta são os componentes do mural de verdade (`CardButton`,
/// `ConnectorLayer`, `InkLayerView`) sobre um `BoardModel` que só existe na memória.
///
/// Simplificado em relação ao mural: não há `BoardWindowSession` (o canvas inteiro depende dela para zoom, rolagem, seleção e
/// desfazer), então o arrasto, a regra de guardar na pasta (`FolderDropTracker`, os mesmos 1,5 s) e a prévia da pasta são
/// versões enxutas, desta demonstração. Abrir um cartão não faz nada.
struct WelcomeBoardDemo: View {
    let scenario: WelcomeDemoScenario

    @State private var content: WelcomeDemoContent
    @State private var area = CGSize(width: 696, height: 296)
    @State private var drag: Drag?
    @State private var hoveredFolder: UUID?
    @State private var hasArrived: Bool
    @State private var isRedoingConnection = false
    @State private var inkCache = InkRenderCache()
    @State private var inkState = InkCanvasState()
    @GestureState private var isDragging = false
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// O espaço de coordenadas em que o arrasto é medido.
    private static let space = "welcome-board"

    private struct Drag {
        let id: UUID
        var translation: CGSize
        var tracker: FolderDropTracker
    }

    init(scenario: WelcomeDemoScenario) {
        self.scenario = scenario
        let content = scenario.makeContent()
        _content = State(initialValue: content)
        _hasArrived = State(initialValue: content.arrivalID == nil)
    }

    var body: some View {
        board
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
            .background(LinearGradient(colors: [Theme.canvas, Theme.canvasDeep], startPoint: .top, endPoint: .bottom))
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator) }
            .overlay(alignment: .bottomTrailing) {
                if content.connection != nil { redoButton }
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                area = $0
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: hoveredFolder)
            // A chegada do cartão: pouco depois de a página abrir.
            .task {
                guard !hasArrived else { return }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.25)) { hasArrived = true }
            }
            // Libera a pasta depois de `armingDelay` com o cartão em cima dela, como o mural faz.
            .task(id: drag?.tracker.candidate) {
                guard drag?.tracker.candidate != nil else { return }
                try? await Task.sleep(for: .seconds(FolderDropTracker.armingDelay))
                guard !Task.isCancelled else { return }
                drag?.tracker.arm()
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
            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                card(item, index: index)
            }
            if !model.board.ink.isEmpty {
                InkLayerView(model: model, viewport: CGRect(origin: .zero, size: area), zoom: 1, cache: inkCache, state: inkState)
                    .allowsHitTesting(false)
            }
            peek(in: model)
        }
    }

    private var visibleItems: [BoardItem] {
        content.model.rootItems.filter { hasArrived || $0.id != content.arrivalID }
    }

    private func card(_ item: BoardItem, index: Int) -> some View {
        let size = BoardLayout.size(of: item)
        let origin = displayedOrigin(of: item)
        return CardButton(
            item: item, model: content.model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false),
            onOpen: {}, onNudge: { id, delta in nudge(id, by: delta) }
        )
        .frame(width: size.width, height: size.height)
        .dropTargetHighlight(highlight(for: item))
        .onHover { inside in hoverChanged(item, inside: inside) }
        .offset(x: origin.x, y: origin.y)
        .zIndex(drag?.id == item.id ? 100 : Double(index))
        .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
        .highPriorityGesture(moveGesture(for: item))
    }

    @ViewBuilder
    private func peek(in model: BoardModel) -> some View {
        if let hoveredFolder, drag == nil, let folder = model.item(id: hoveredFolder) {
            let children = model.children(of: hoveredFolder)
            let size = BoardLayout.size(of: folder)
            let width = WelcomeFolderPeek.width(of: children)
            // À direita do leque da pasta, sem passar da borda da demonstração.
            let folderRight = CGFloat(folder.position.x + size.width)
            let x = min(folderRight + FolderCard.fanReach + 12, area.width - width - 8)
            WelcomeFolderPeek(children: children, model: model)
                .offset(x: max(x, 8), y: folder.position.y)
                .zIndex(200)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    private var redoButton: some View {
        Button("Refazer a ligação", systemImage: "link") { redoConnection() }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isRedoingConnection)
            .padding(12)
            .accessibilityIdentifier("welcome-redo-connection")
    }

    // MARK: Geometria

    /// Onde o cartão está desenhado agora: a posição dele mais o quanto o arrasto já andou.
    private func displayedOrigin(of item: BoardItem) -> CGPoint {
        let translation = drag?.id == item.id ? drag?.translation ?? .zero : .zero
        return CGPoint(x: item.position.x + translation.width, y: item.position.y + translation.height)
    }

    /// Mantém o cartão dentro da demonstração (a pasta leva em conta o leque que sai pela direita).
    private func clamped(_ point: CGPoint, for item: BoardItem) -> BoardPoint {
        let size = BoardLayout.size(of: item)
        let reach = item.kind == .folder ? Double(FolderCard.fanReach) : 0
        let x = min(max(point.x, 0), max(Double(area.width) - size.width - reach, 0))
        let y = min(max(point.y, 0), max(Double(area.height) - size.height, 0))
        return BoardPoint(x: x, y: y)
    }

    /// A pasta solta sob o ponto, se houver; `excluding` é o cartão arrastado, que não vai para dentro de si mesmo.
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

    // MARK: Gestos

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

    private func finishDrag(of item: BoardItem, at location: CGPoint, translation: CGSize) {
        guard var final = drag, final.id == item.id else { return }
        if item.kind != .folder {
            final.tracker.update(folderUnderPointer: folderID(at: location, excluding: item.id))
            // Decide pelo tempo decorrido sobre a pasta, e não pela tarefa que a libera: com o sistema ocupado, ela pode
            // acordar só depois do soltar.
            final.tracker.arm()
            if let destination = final.tracker.target {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.3)) {
                    content.model.moveIntoFolder(item.id, folderID: destination)
                    drag = nil
                }
                return
            }
        }
        let target = clamped(CGPoint(x: item.position.x + translation.width, y: item.position.y + translation.height), for: item)
        // Sem animação: o cartão já estava onde a pessoa o soltou.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            content.model.move(item.id, to: target)
            drag = nil
        }
    }

    /// Mover sem arrastar, para quem usa VoiceOver ou o teclado (as ações "Mover" do cartão).
    private func nudge(_ id: UUID, by delta: CGSize) {
        guard let item = content.model.item(id: id), item.parentID == nil else { return }
        let target = clamped(CGPoint(x: item.position.x + delta.width, y: item.position.y + delta.height), for: item)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { content.model.move(id, to: target) }
    }

    private func hoverChanged(_ item: BoardItem, inside: Bool) {
        guard item.kind == .folder else { return }
        if inside {
            if drag == nil { hoveredFolder = item.id }
        } else if hoveredFolder == item.id {
            hoveredFolder = nil
        }
    }

    private func highlight(for item: BoardItem) -> DropHighlightState {
        guard item.kind == .folder, let tracker = drag?.tracker, tracker.candidate == item.id else { return .none }
        return tracker.isArmed ? .armed : .pending
    }

    // MARK: Ligação

    /// Apaga a ligação e a desenha de novo, para a pessoa ver a seta aparecer.
    private func redoConnection() {
        guard let connection = content.connection, !isRedoingConnection else { return }
        isRedoingConnection = true
        let model = content.model
        let ids = Set(model.board.connectors.map(\.id))
        withAnimation(.easeOut(duration: 0.2)) { _ = model.removeConnectors(ids: ids) }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeIn(duration: 0.3)) { _ = model.addConnector(from: connection.from, to: connection.to) }
            isRedoingConnection = false
        }
    }
}
