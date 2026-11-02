import Foundation
import Testing

@testable import MuralKit

@Suite("Resumo do conteúdo do mural")
struct BoardSummaryTests {
    private func card(_ kind: ItemKind, title: String = "Cartão", parent: UUID? = nil, color: TagColor? = nil) -> BoardItem {
        BoardItem(kind: kind, title: title, parentID: parent, colorTag: color)
    }

    @Test("Mural vazio não tem tipos, pastas nem total")
    func emptyBoard() {
        let summary = BoardSummary.make(from: Board())

        #expect(summary.total == 0)
        #expect(summary.contentCount == 0)
        #expect(summary.presentKinds.isEmpty)
        #expect(summary.folders.isEmpty)
    }

    @Test("Conta por tipo, em qualquer nível, e lista só os tipos presentes na ordem de exibição")
    func countsByKind() {
        let folder = card(.folder, title: "Casa", color: .blue)
        let items = [
            card(.sticky), card(.image), card(.image, parent: folder.id), card(.link, parent: folder.id), folder,
        ]

        let summary = BoardSummary.make(from: Board(items: items))

        #expect(summary.count(of: .image) == 2)
        #expect(summary.count(of: .sticky) == 1)
        #expect(summary.count(of: .video) == 0)
        #expect(summary.presentKinds == [.image, .sticky, .link, .folder])
        #expect(summary.total == 5)
        #expect(summary.folderCount == 1)
        #expect(summary.contentCount == 4)
    }

    @Test("Cada pasta traz nome, cor e quantos cartões guarda diretamente; pasta dentro de pasta conta como um cartão")
    func folderDetails() {
        let outer = card(.folder, title: "Fora", color: .red)
        let inner = card(.folder, title: "Dentro", parent: outer.id)
        let items = [outer, inner, card(.text, parent: outer.id), card(.text, parent: inner.id)]

        let summary = BoardSummary.make(from: Board(items: items))

        #expect(summary.folders.map(\.name) == ["Fora", "Dentro"])
        #expect(summary.folders.map(\.itemCount) == [2, 1])
        #expect(summary.folders.first?.color == .red)
        #expect(summary.folders.last?.color == nil)
        #expect(summary.folderCount == 2)
    }

    @Test("Textos livres ficam à parte dos cartões")
    func freeTexts() {
        var board = Board(items: [card(.sticky)])
        board.freeTexts = [BoardFreeText(text: "a", position: .zero), BoardFreeText(text: "b", position: .zero)]

        let summary = BoardSummary.make(from: board)

        #expect(summary.freeTextCount == 2)
        #expect(summary.total == 1)
    }
}
