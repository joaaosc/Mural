import Foundation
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
        #expect(first.position == BoardPoint(x: 910, y: 710))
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
