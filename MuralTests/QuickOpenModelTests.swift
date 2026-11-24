import Foundation
import MuralKit
import Testing

@testable import Mural

/// O Abrir Rápido (⌘K): filtro aproximado, escolha por teclado e o que acontece ao confirmar ou fechar.
@Suite("Abrir Rápido")
@MainActor
struct QuickOpenModelTests {
    private func item(_ title: String, kind: QuickOpenItem.Kind = .board, action: @escaping @MainActor () -> Void = {})
        -> QuickOpenItem
    {
        QuickOpenItem(id: "\(kind.rawValue)-\(title)", kind: kind, title: title, symbol: "star", action: action)
    }

    private func titles(_ model: QuickOpenModel) -> [String] { model.rows.map(\.item.title) }

    @Test("Abrir lista tudo na ordem recebida, até o limite")
    func presentListsEverythingUpToTheLimit() {
        let model = QuickOpenModel()
        model.present((0..<50).map { item("Mural \($0)") })

        #expect(model.isPresented)
        #expect(model.rows.count == QuickOpenModel.resultLimit)
        #expect(model.rows.first?.item.title == "Mural 0")
        #expect(model.selection == 0)
        #expect(model.focusRequest == 1)
    }

    @Test("Digitar filtra por letras na ordem e ordena por começo de palavra")
    func typingFiltersFuzzily() {
        let model = QuickOpenModel()
        model.present([item("Anime"), item("Nome"), item("Novo Mural"), item("Receitas")])

        model.query = "nm"

        #expect(titles(model) == ["Novo Mural", "Nome", "Anime"])
        #expect(model.rows.first?.positions == [0, 5])
        model.query = "ACAO"
        #expect(model.rows.isEmpty)
    }

    @Test("Setas andam pela lista e dão a volta nas pontas")
    func arrowKeysWrap() {
        let model = QuickOpenModel()
        model.present([item("A"), item("B"), item("C")])

        model.moveSelection(by: -1)
        #expect(model.selection == 2)
        model.moveSelection(by: 1)
        #expect(model.selection == 0)
        model.moveSelection(by: 1)
        #expect(model.selection == 1)
    }

    @Test("Mudar o texto volta a escolha para a primeira linha")
    func editingResetsSelection() {
        let model = QuickOpenModel()
        model.present([item("Alfa"), item("Alfinete"), item("Alho")])
        model.moveSelection(by: 2)

        model.query = "al"

        #expect(model.selection == 0)
    }

    @Test("Confirmar fecha o painel, avisa o fechamento e executa a linha escolhida")
    func activateRunsTheSelectedAction() {
        var opened: [String] = []
        var closeCount = 0
        let model = QuickOpenModel()
        model.onClose = { closeCount += 1 }
        model.present([item("Primeiro") { opened.append("Primeiro") }, item("Segundo") { opened.append("Segundo") }])
        model.moveSelection(by: 1)

        model.activateSelected()

        #expect(opened == ["Segundo"])
        #expect(closeCount == 1)
        #expect(!model.isPresented)
        #expect(model.rows.isEmpty)
        #expect(model.query.isEmpty)
    }

    @Test("Esc fecha sem executar nada, e fechar de novo não avisa duas vezes")
    func dismissDoesNotRunAnything() {
        var ran = false
        var closeCount = 0
        let model = QuickOpenModel()
        model.onClose = { closeCount += 1 }
        model.present([item("Um") { ran = true }])
        model.query = "um"

        model.dismiss()
        model.dismiss()
        model.activateSelected()

        #expect(!ran)
        #expect(closeCount == 1)
        #expect(!model.isPresented)
    }

    @Test("Sem resultado, confirmar não faz nada e o painel continua aberto")
    func activatingWithoutRowsKeepsThePanelOpen() {
        var ran = false
        let model = QuickOpenModel()
        model.present([item("Um") { ran = true }])
        model.query = "zzz"

        model.activateSelected()
        model.moveSelection(by: 1)

        #expect(!ran)
        #expect(model.isPresented)
        #expect(model.rows.isEmpty)
    }

    @Test("Abrir de novo recomeça: texto vazio, escolha na primeira linha e novo pedido de teclado")
    func presentingAgainStartsOver() {
        let model = QuickOpenModel()
        model.present([item("Um"), item("Dois")])
        model.query = "do"
        model.dismiss()

        model.present([item("Três")])

        #expect(model.query.isEmpty)
        #expect(titles(model) == ["Três"])
        #expect(model.focusRequest == 2)
    }

    @Test("Os comandos só aparecem quando o menu os deixaria habilitados")
    func commandsFollowAvailability() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("QuickOpen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))

        let commands = QuickOpenCommands.items(for: tabs)
        let byTitle = Dictionary(uniqueKeysWithValues: commands.map { ($0.title, $0) })

        // Sem mural aberto: os de janela entram, os do mural da frente não.
        #expect(byTitle["Novo Mural…"]?.shortcut == "⌘N")
        #expect(byTitle["Abrir Mural…"]?.shortcut == "⌘O")
        #expect(byTitle["Ajuda do Buvard"] != nil)
        #expect(byTitle["Novo Card de Texto"] == nil)
        #expect(byTitle["Renomear Mural…"] == nil)
        #expect(byTitle["Inserir Diagrama…"] == nil, "sem mural aberto não há onde inserir")
        #expect(byTitle["Fechar Aba"] == nil)
        #expect(commands.allSatisfy { $0.kind == .command })
    }
}
