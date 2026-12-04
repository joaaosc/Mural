import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O cartão do mural oferece as mesmas ações pelo menu de contexto e pela acessibilidade, e cada uma chama o que o mural passou
/// por último: o menu e as ações não podem ficar presos a uma versão antiga do cartão.
@Suite("Ações do cartão")
@MainActor
struct CardButtonActionsTests {
    @Observable
    final class Host {
        var item: BoardItem
        /// Muda o que o mural passa ao cartão (fechos novos), como a cada passada do mural.
        var generation = 0
        init(item: BoardItem) { self.item = item }
    }

    final class Log {
        var opened: [Int] = []
        var renamed: [Int] = []
        var nudges: [CGSize] = []
        var deleted: [UUID] = []
    }

    private struct HostView: View {
        let host: Host
        let model: BoardModel
        let log: Log
        @Namespace private var namespace

        var body: some View {
            let generation = host.generation
            CardButton(
                item: host.item, model: model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false),
                onOpen: { log.opened.append(generation) },
                onDelete: { log.deleted.append($0) },
                onNudge: { _, delta in log.nudges.append(delta) },
                onRename: { _ in log.renamed.append(generation) },
                onEditCaption: { _ in },
                onEditTags: { _ in }
            )
            .frame(width: 160, height: 120)
        }
    }

    private struct Fixture {
        let host: Host
        let log: Log
        let view: NSHostingView<HostView>
        let window: NSWindow
    }

    private func makeFixture(_ item: BoardItem, others: [BoardItem] = []) -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralCardActions-\(UUID().uuidString)")
        let model = BoardModel(
            board: Board(items: [item] + others), store: BoardStore(directory: directory), persistence: .deferred)
        let host = Host(item: item)
        let log = Log()
        let view = NSHostingView(rootView: HostView(host: host, model: model, log: log))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 160, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        return Fixture(host: host, log: log, view: view, window: window)
    }

    private func close(_ fixture: Fixture) {
        fixture.window.orderOut(nil)
        fixture.window.contentView = nil
    }

    private func settle(_ view: NSView) async throws {
        for _ in 0..<5 {
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// O menu que o clique direito no meio do cartão abriria.
    private func contextMenu(_ fixture: Fixture) throws -> NSMenu {
        let event = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: CGPoint(x: 80, y: 60), modifierFlags: [], timestamp: 0,
                windowNumber: fixture.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        return try #require(fixture.view.menu(for: event), "o cartão deveria ter menu de contexto")
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
    }

    private func perform(_ title: String, in menu: NSMenu) throws {
        let index = try #require(menu.items.firstIndex { $0.title == title }, "falta \(title) em \(titles(menu))")
        menu.performActionForItem(at: index)
    }

    /// Uma lista da acessibilidade do objeto (`accessibilityChildren`, `accessibilityCustomActions`), lida pelo próprio getter:
    /// os nós do SwiftUI não são `NSAccessibilityElement`, e o protocolo tem as duas formas (método e propriedade) com o mesmo nome.
    private func accessibilityList(_ node: Any, _ getter: String) -> [Any] {
        let selector = NSSelectorFromString(getter)
        guard let object = node as? NSObject, object.responds(to: selector) else { return [] }
        return object.perform(selector)?.takeUnretainedValue() as? [Any] ?? []
    }

    private func customActions(_ node: Any) -> [NSAccessibilityCustomAction] {
        accessibilityList(node, "accessibilityCustomActions").compactMap { $0 as? NSAccessibilityCustomAction }
    }

    /// Os elementos de acessibilidade da janela que oferecem ações próprias.
    private func elementsWithActions(in root: Any, depth: Int = 0) -> [Any] {
        guard depth < 30 else { return [] }
        var found: [Any] = customActions(root).isEmpty ? [] : [root]
        for child in accessibilityList(root, "accessibilityChildren") {
            found += elementsWithActions(in: child, depth: depth + 1)
        }
        return found
    }

    /// Se algum elemento da árvore tem rótulo: é o sinal de que o SwiftUI montou a acessibilidade da janela.
    private func hasLabeledElement(in root: Any, depth: Int = 0) -> Bool {
        guard depth < 30 else { return false }
        let selector = NSSelectorFromString("accessibilityLabel")
        if let object = root as? NSObject, object.responds(to: selector),
            let label = object.perform(selector)?.takeUnretainedValue() as? String, !label.isEmpty
        {
            return true
        }
        return accessibilityList(root, "accessibilityChildren").contains { hasLabeledElement(in: $0, depth: depth + 1) }
    }

    /// A ordem em que o AppKit entrega as ações de mover ao VoiceOver hoje (a inversa da lista de `NudgeDirection`).
    private static let nudgeTitles = ["Mover para baixo", "Mover para cima", "Mover para a direita", "Mover para a esquerda"]

    /// O menu de uma nota solta num mural com uma pasta ("—" é separador): o de antes de o menu virar uma view própria, mais a
    /// dobra por nota depois de Exportar.
    private static let noteMenu = [
        "Abrir", "Renomear…", "Adicionar legenda…", "Adicionar etiquetas…", "Salvar no Notas", "Exportar", "Dobrar Parágrafos",
        "Mover para a pasta", "—", "Cor", "—", "Apagar…",
    ]

    private func makeNoteFixture() -> Fixture {
        makeFixture(
            BoardItem(kind: .text, title: "Nota", text: "Corpo da nota."),
            others: [BoardItem(kind: .folder, title: "Pasta de destino")])
    }

    @Test("O menu de uma nota tem os itens de sempre, na ordem, e o destino da pasta no submenu")
    func noteMenuItems() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        let menu = try contextMenu(fixture)
        let shown = titles(menu)
        Attachment.record(shown.joined(separator: "\n"), named: "menu-nota.txt")
        #expect(shown == Self.noteMenu)
        let folders = try #require(menu.items.first { $0.title == "Mover para a pasta" }?.submenu)
        #expect(titles(folders) == ["Pasta de destino"])
    }

    @Test("O menu de uma foto diz Adicionar Título… e, com título da pessoa, Editar Título…")
    func photoTitleMenuAndLabel() async throws {
        let fixture = makeFixture(BoardItem(kind: .image, title: "IMG_0042"))
        defer { close(fixture) }
        try await settle(fixture.view)
        let shown = titles(try contextMenu(fixture))
        #expect(shown.contains("Adicionar Título…") && !shown.contains("Renomear…"))

        fixture.host.item.title = "Praia"
        fixture.host.item.titleSetByUser = true
        try await settle(fixture.view)
        #expect(titles(try contextMenu(fixture)).contains("Editar Título…"))
    }

    @Test("O menu chama o que o mural passou por último, mesmo depois de o cartão ser refeito")
    func menuUsesLatestActions() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        try perform("Abrir", in: contextMenu(fixture))
        #expect(fixture.log.opened == [0])

        fixture.host.generation = 1
        try await settle(fixture.view)
        try perform("Abrir", in: contextMenu(fixture))
        try perform("Renomear…", in: contextMenu(fixture))
        #expect(fixture.log.opened == [0, 1], "o Abrir deveria chamar o fecho novo")
        #expect(fixture.log.renamed == [1], "o Renomear deveria chamar o fecho novo")
    }

    @Test("O menu acompanha o cartão: legenda e etiquetas novas mudam os itens")
    func menuFollowsTheCard() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        #expect(titles(try contextMenu(fixture)).contains("Adicionar legenda…"))

        fixture.host.item.caption = "Uma legenda"
        fixture.host.item.tags = ["viagem"]
        try await settle(fixture.view)
        let shown = titles(try contextMenu(fixture))
        #expect(shown.contains("Editar legenda…") && !shown.contains("Adicionar legenda…"), "\(shown)")
        #expect(shown.contains("Editar etiquetas…") && !shown.contains("Adicionar etiquetas…"), "\(shown)")
    }

    @Test("Apagar… do menu pede a confirmação do cartão")
    func deleteAsksForConfirmation() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        try perform("Apagar…", in: contextMenu(fixture))
        try await settle(fixture.view)
        let sheet = try #require(fixture.window.attachedSheet, "a confirmação de apagar deveria abrir")
        fixture.window.endSheet(sheet)
    }

    @Test("Cancelar preserva o cartão e uma nova confirmação apaga somente o item pedido")
    func deleteCanCancelAndConfirmAgain() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        try perform("Apagar…", in: contextMenu(fixture))
        try await settle(fixture.view)
        let first = try #require(fixture.window.attachedSheet)
        try button("Cancelar", in: first.contentView).performClick(nil)
        try await settle(fixture.view)
        #expect(fixture.log.deleted.isEmpty)
        #expect(fixture.window.attachedSheet == nil)

        fixture.host.generation += 1
        try await settle(fixture.view)
        try perform("Apagar…", in: contextMenu(fixture))
        try await settle(fixture.view)
        let second = try #require(fixture.window.attachedSheet)
        try button("Apagar", in: second.contentView).performClick(nil)
        try await settle(fixture.view)
        #expect(fixture.log.deleted == [fixture.host.item.id])
        #expect(fixture.log.opened.isEmpty)
    }

    private func button(_ title: String, in view: NSView?) throws -> NSButton {
        func buttons(in view: NSView) -> [NSButton] {
            (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
        }
        return try #require(view.flatMap { buttons(in: $0).first { $0.title == title } }, "falta o botão \(title)")
    }

    @Test("As quatro ações de mover do VoiceOver, com os nomes e na ordem de sempre, movem o passo de cada direção")
    func nudgeActions() async throws {
        let fixture = makeNoteFixture()
        defer { close(fixture) }
        try await settle(fixture.view)
        let elements = elementsWithActions(in: fixture.view)
        // O SwiftUI só monta a árvore de acessibilidade com um leitor ligado ao processo (VoiceOver, Controle por Voz ou
        // outro cliente de acessibilidade): sem ele a janela não expõe nem o rótulo do cartão, e não há o que conferir aqui.
        // Com o cartão na árvore e sem as ações, o teste falha de verdade.
        if elements.isEmpty, !hasLabeledElement(in: fixture.view) {
            withKnownIssue("árvore de acessibilidade não montada: nenhum leitor de acessibilidade ligado ao processo") {
                Issue.record("sem a árvore de acessibilidade não dá para conferir as ações de mover")
            }
            return
        }
        let card = try #require(elements.first, "o cartão deveria oferecer ações próprias")
        let actions = customActions(card)
        #expect(actions.map(\.name) == Self.nudgeTitles)
        for action in actions {
            if let handler = action.handler {
                _ = handler()
            } else if let target = action.target as? NSObject, let selector = action.selector {
                _ = target.perform(selector, with: action)
            }
        }
        // Cada ação move o passo da direção do próprio nome.
        let expected = actions.compactMap { action in
            NudgeDirection.allCases.first { $0.title == action.name }?.offset(step: NudgeDirection.accessibilityStep)
        }
        #expect(expected.count == 4)
        #expect(fixture.log.nudges == expected)
    }
}
