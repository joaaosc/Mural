import Foundation
import Testing

@testable import MuralKit

/// Integridade do mural: nenhum caminho cria cartão sem pai válido, e ids repetidos vindos de arquivo não derrubam o app.
@MainActor
@Suite("Integridade do mural")
struct BoardIntegrityTests {
    private func makeModel(_ board: Board = Board()) -> BoardModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralIntegrity-\(UUID().uuidString)")
        return BoardModel(board: board, store: BoardStore(directory: directory), persistence: .deferred)
    }

    /// A mesma conferência que recusa o pacote inteiro quando um cartão tem pai inválido (`invalidItemParent`).
    private func validate(_ board: Board) async throws {
        let items = FileManager.default.temporaryDirectory.appendingPathComponent("MuralIntegrityItems-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: items) }
        try await BoardPortablePackageService(availableCapacity: { _ in nil }).validateBoard(board, itemsURL: items)
    }

    private let appLink = AppLinkDraft(app: .notes, url: URL(string: "applenotes:note/1")!, title: "Compras")

    // MARK: Cartão órfão

    @Test("Importar para uma pasta apagada deixa os cartões soltos no mural e o pacote válido")
    func importIntoDeletedFolderLandsLoose() async throws {
        let model = makeModel()
        let folder = model.createFolder(named: "Pasta")
        model.delete(folder.id)
        #expect(model.item(id: folder.id) == nil)

        let contacts = model.importContacts([ContactSnapshot(organization: "Empresa")], into: folder.id)
        let links = model.importAppLinks([appLink], into: folder.id)
        let reminders = model.addReminders([ReminderSnapshot(identifier: "lembrete-1", title: "Pagar")], into: folder.id)

        #expect(contacts.count == 1 && links.count == 1 && reminders.count == 1)
        let ids = Set(contacts.map(\.id) + links + reminders.map(\.id))
        #expect(model.rootItems.filter { ids.contains($0.id) }.count == 3, "todos soltos no mural, nenhum órfão")
        #expect(model.board.items.allSatisfy { $0.parentID == nil })
        try await validate(model.board)
    }

    @Test("Pai que não é pasta também manda o cartão para o mural")
    func importIntoNonFolderLandsLoose() async throws {
        let model = makeModel()
        let note = model.createNote()
        let created = model.importContacts([ContactSnapshot(organization: "Empresa")], into: note.id)
        #expect(created.count == 1 && created[0].parentID == nil)
        #expect(model.item(id: created[0].id)?.parentID == nil)
        try await validate(model.board)
    }

    @Test("Post-it com lugar na pasta perde o lugar ao ir para o mural")
    func detachedStickyForgetsFolderPlacement() throws {
        let model = makeModel()
        var sticky = BoardItem(kind: .sticky, title: "", parentID: UUID())
        sticky.folderPosition = BoardPoint(x: 10, y: 10)
        let placed = model.insertBatch([sticky])
        #expect(placed[0].parentID == nil && placed[0].folderPosition == nil)
        #expect(model.board.formatVersion == model.board.requiredFormatVersion)
    }

    @Test("Pasta que existe segue recebendo o cartão dentro dela")
    func importIntoExistingFolderStaysInside() async throws {
        let model = makeModel()
        let folder = model.createFolder(named: "Pasta")
        let created = model.importContacts([ContactSnapshot(organization: "Empresa")], into: folder.id)
        #expect(created[0].parentID == folder.id)
        #expect(model.children(of: folder.id).map(\.id) == [created[0].id])
        try await validate(model.board)
    }

    @Test("Lote com a pasta e o filho juntos mantém o filho dentro")
    func batchWithFolderAndChildKeepsTheChild() async throws {
        let model = makeModel()
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let child = BoardItem(kind: .text, title: "Filho", parentID: folder.id)
        let placed = model.insertBatch([folder, child])
        #expect(placed.map(\.parentID) == [nil, folder.id])
        try await validate(model.board)
    }

    @Test("Pasta que vai solta leva o conteúdo do lote junto, com o filho antes ou depois dela", arguments: [true, false])
    func detachedFolderKeepsItsBatchContent(childFirst: Bool) async throws {
        let model = makeModel()
        let folder = BoardItem(kind: .folder, title: "Pasta", parentID: UUID())
        let child = BoardItem(kind: .text, title: "Filho", parentID: folder.id)
        let placed = model.insertBatch(childFirst ? [child, folder] : [folder, child])
        let byID = Dictionary(uniqueKeysWithValues: placed.map { ($0.id, $0) })
        #expect(byID[folder.id]?.parentID == nil, "a pasta sem pai vai solta para o mural")
        #expect(byID[child.id]?.parentID == folder.id, "o filho continua dentro dela")
        try await validate(model.board)
    }

    @Test("App já presente no mural, importado para uma pasta apagada, é reconhecido como repetido")
    func appLinkAlreadyOnBoardIsSkippedWhenFolderIsGone() throws {
        let model = makeModel()
        let folder = model.createFolder(named: "Pasta")
        #expect(model.importAppLinks([appLink]).count == 1)
        model.delete(folder.id)

        let again = model.importAppLinks([appLink], into: folder.id)

        #expect(again.isEmpty, "o aviso \"Este item já está no mural.\" depende de nada ser criado")
        #expect(model.board.items.filter { $0.kind == .appLink }.count == 1)
    }

    // MARK: Ids repetidos

    @Test("Organizar com ids repetidos no mural não derruba o app; vale o primeiro de cada id")
    func arrangeWithRepeatedIDsDoesNotCrash() throws {
        let id = UUID()
        let first = BoardItem(id: id, kind: .text, title: "Primeiro", position: BoardPoint(x: 10, y: 10))
        let second = BoardItem(id: id, kind: .text, title: "Segundo", position: BoardPoint(x: 20, y: 20))
        let model = makeModel(Board(items: [first, second]))

        let previous = model.arrange([id: BoardPoint(x: 500, y: 500)])

        #expect(previous == [id: first.position])
    }

    @Test("Organizar e desfazer com id repetido movem só o primeiro cartão do id")
    func arrangeAndUndoWithRepeatedIDMoveOnlyTheFirstCopy() throws {
        let id = UUID()
        let first = BoardItem(id: id, kind: .text, title: "Primeiro", position: BoardPoint(x: 100, y: 100))
        let second = BoardItem(id: id, kind: .text, title: "Segundo", position: BoardPoint(x: 600, y: 100))
        let model = makeModel(Board(items: [first, second]))

        let undo = model.arrange([id: BoardPoint(x: 300, y: 300)])
        #expect(model.board.items[0].position == BoardPoint(x: 300, y: 300))
        #expect(model.board.items[1].position == BoardPoint(x: 600, y: 100))

        model.arrange(undo)
        #expect(model.board.items[0].position == BoardPoint(x: 100, y: 100))
        #expect(model.board.items[1].position == BoardPoint(x: 600, y: 100))
    }

    @Test("Desfazer organizar com id repetido já no destino devolve cada cartão ao lugar de onde saiu")
    func undoArrangeWithRepeatedIDAlreadyAtTargetRestoresEachCard() throws {
        let id = UUID()
        let other = BoardItem(kind: .text, title: "Outro", position: BoardPoint(x: 900, y: 900))
        let first = BoardItem(id: id, kind: .text, title: "Primeiro", position: BoardPoint(x: 100, y: 100))
        let second = BoardItem(id: id, kind: .text, title: "Segundo", position: BoardPoint(x: 600, y: 100))
        let model = makeModel(Board(items: [first, second, other]))

        // A primeira cópia já está em (100,100); só o outro cartão se move.
        let undo = model.arrange([id: BoardPoint(x: 100, y: 100), other.id: BoardPoint(x: 300, y: 300)])
        model.arrange(undo)

        #expect(model.board.items[0].position == BoardPoint(x: 100, y: 100))
        #expect(model.board.items[1].position == BoardPoint(x: 600, y: 100))
        #expect(model.board.items[2].position == BoardPoint(x: 900, y: 900))
    }

    @Test("Ids repetidos sobrevivem à codificação e à leitura")
    func repeatedIDsSurviveDecoding() throws {
        let id = UUID()
        let board = Board(items: [
            BoardItem(id: id, kind: .text, title: "Primeiro", position: BoardPoint(x: 100, y: 100)),
            BoardItem(id: id, kind: .text, title: "Segundo", position: BoardPoint(x: 600, y: 100)),
        ])
        let decoded = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
        #expect(decoded.items.count == 2)
        #expect(decoded.items.map(\.position) == [BoardPoint(x: 100, y: 100), BoardPoint(x: 600, y: 100)])
    }

    @Test("Inserir numa pasta de id repetido não derruba o app e usa a primeira")
    func insertIntoFolderWithRepeatedIDDoesNotCrash() throws {
        let id = UUID()
        let model = makeModel(Board(items: [BoardItem(id: id, kind: .folder, title: "A"), BoardItem(id: id, kind: .folder, title: "B")]))
        let created = model.importContacts([ContactSnapshot(organization: "Empresa")], into: id)
        #expect(created[0].parentID == id)
    }
}
