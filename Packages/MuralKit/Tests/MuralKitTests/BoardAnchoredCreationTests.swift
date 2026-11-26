import Foundation
import MuralDiagram
import Testing

@testable import MuralKit

@Suite("Cartão novo no centro da área visível")
@MainActor
struct BoardAnchoredCreationTests {
    private let anchor = BoardPoint(x: 1000, y: 800)

    private func makeModel() -> BoardModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralAnchor-\(UUID().uuidString)")
        return BoardModel(store: BoardStore(directory: directory), seedIfEmpty: false)
    }

    private func center(_ item: BoardItem) -> [Double] {
        let size = BoardLayout.size(of: item)
        return [item.position.x + size.width / 2, item.position.y + size.height / 2]
    }

    @Test("Nota, post-it, pasta e lembretes nascem centrados na âncora")
    func eachKindIsCentered() {
        let model = makeModel()
        #expect(center(model.createNote(anchor: anchor)) == [1000, 800])
        let sticky = model.createSticky(anchor: BoardPoint(x: 3000, y: 800))
        #expect(center(sticky) == [3000, 800])
        #expect(center(model.createFolder(named: "Pasta", anchor: BoardPoint(x: 5000, y: 800))) == [5000, 800])
        let reminder = ReminderSnapshot(identifier: "R-1", title: "Lembrete")
        let created = model.addReminders([reminder], anchor: BoardPoint(x: 7000, y: 800))
        #expect(center(created[0]) == [7000, 800])
    }

    @Test("Cartão novo não nasce por cima de texto livre nem de diagrama na mesma âncora")
    func avoidsFreeTextAndDiagrams() throws {
        let model = makeModel()
        let text = model.createFreeText("Solto", anchor: anchor)
        let textSize = BoardLayout.size(of: text)
        let sticky = model.createSticky(anchor: anchor)
        #expect(!BoardLayout.overlaps(sticky.position, BoardLayout.size(of: sticky), text.position, textSize, gap: 0))

        let diagram = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Nó")]))
        let frame = try #require(diagram.bounds)
        #expect(model.addDiagram(diagram))
        let note = model.createNote(anchor: BoardPoint(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2))
        #expect(
            !BoardLayout.overlaps(
                note.position, BoardLayout.size(of: note), BoardPoint(x: frame.x, y: frame.y), (frame.width, frame.height), gap: 0))
    }

    @Test("Cartão que sai da pasta não cai por cima de texto livre nem de diagrama")
    func movedOutOfFolderAvoidsFreeTextAndDiagram() throws {
        // A pasta fica longe do canto, para a primeira vaga da grade (80, 80) continuar livre de cartões.
        func stickyInFolder(_ model: BoardModel) -> BoardItem {
            let folder = model.createFolder(named: "Pasta", anchor: BoardPoint(x: 5000, y: 5000))
            return model.createSticky(into: folder.id)
        }

        let withText = makeModel()
        let first = stickyInFolder(withText)
        let text = withText.createFreeText("x", at: BoardPoint(x: 80, y: 80))
        withText.moveToBoard(first.id)
        let movedFirst = try #require(withText.item(id: first.id))
        #expect(movedFirst.parentID == nil)
        #expect(
            !BoardLayout.overlaps(movedFirst.position, BoardLayout.size(of: movedFirst), text.position, BoardLayout.size(of: text), gap: 0))

        let withDiagram = makeModel()
        let second = stickyInFolder(withDiagram)
        let diagram = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Nó", x: 80, y: 80)]))
        let frame = try #require(diagram.bounds)
        #expect(withDiagram.addDiagram(diagram))
        let diagramOrigin = BoardPoint(x: frame.x, y: frame.y)
        // Prova de que o cenário é real: a busca que só olha os cartões soltos cairia em cima do diagrama.
        let cardsOnly = BoardLayout.freePosition(for: second, avoiding: withDiagram.board.rootItems)
        try #require(
            BoardLayout.overlaps(cardsOnly, BoardLayout.size(of: second), diagramOrigin, (frame.width, frame.height), gap: 0))
        withDiagram.moveToBoard(second.id)
        let movedSecond = try #require(withDiagram.item(id: second.id))
        #expect(movedSecond.parentID == nil)
        #expect(
            !BoardLayout.overlaps(
                movedSecond.position, BoardLayout.size(of: movedSecond), diagramOrigin, (frame.width, frame.height), gap: 0))
    }

    @Test("Com o lugar ocupado, o cartão abre espaço ao redor da âncora sem sobrepor")
    func collisionMovesAway() {
        let model = makeModel()
        let first = model.createNote(anchor: anchor)
        let second = model.createNote(anchor: anchor)
        #expect(first.position != second.position)
        #expect(!BoardLayout.overlaps(first.position, BoardLayout.size(of: first), second.position, BoardLayout.size(of: second), gap: 24))
    }

    @Test("Texto livre nasce centrado na âncora e se desloca quando ocupado")
    func freeTextIsCentered() {
        let model = makeModel()
        let first = model.createFreeText("a", anchor: anchor)
        #expect(first.position == BoardPoint(x: 880, y: 740))
        let second = model.createFreeText("b", anchor: anchor)
        #expect(second.position != first.position)
    }

    @Test("Sem âncora o comportamento é o de antes: primeira vaga a partir de (80, 80)")
    func withoutAnchorKeepsOldBehavior() {
        let model = makeModel()
        #expect(model.createNote().position == BoardPoint(x: 80, y: 80))
        #expect(model.createFreeText("a").position.x >= 80)
    }
}
