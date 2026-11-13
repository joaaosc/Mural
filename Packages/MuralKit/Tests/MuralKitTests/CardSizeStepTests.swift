import Foundation
import Testing

@testable import MuralKit

@Suite("Tamanhos Normal, Grande e Extra")
struct CardSizeStepTests {
    private static let kinds: [ItemKind] = [.text, .checklist, .pdf, .link, .book, .music]

    private func booksApp() throws -> BoardItem {
        let url = try #require(URL(string: "https://books.apple.com/br/book/dom-casmurro/id548161153"))
        let draft = try #require(AppLinkClassifier.classify(url, title: "Livro"))
        return BoardItem(kind: .appLink, title: "Livro", appLink: draft.snapshot)
    }

    private func sides(_ size: (width: Double, height: Double)) -> [Double] { [size.width, size.height] }

    @Test("Cada tipo tem os três passos: o padrão, 1,25x e 1,5x, em pontos inteiros")
    func stepsPerKind() throws {
        let items = Self.kinds.map { BoardItem(kind: $0, title: "x") } + [try booksApp()]
        for item in items {
            #expect(BoardLayout.supportsSizeSteps(item), "\(item.kind)")
            let standard = BoardLayout.cardSize(for: item)
            #expect(BoardLayout.size(of: .normal, for: item) == BoardSize(width: standard.width, height: standard.height))
            for (step, factor) in [(CardSizeStep.large, 1.25), (.extraLarge, 1.5)] {
                let size = BoardLayout.size(of: step, for: item)
                #expect(size.width == size.width.rounded() && size.height == size.height.rounded())
                #expect(abs(size.width - standard.width * factor) <= 0.5 && abs(size.height - standard.height * factor) <= 0.5)
            }
        }
        #expect(BoardLayout.size(of: .large, for: BoardItem(kind: .text, title: "n")) == BoardSize(width: 150, height: 188))
        #expect(BoardLayout.size(of: .extraLarge, for: BoardItem(kind: .book, title: "l")) == BoardSize(width: 225, height: 338))
    }

    @Test("Tipos sem passos continuam sem eles, e nenhum ganha alças")
    func otherKindsDoNotChange() {
        for kind in [ItemKind.sticky, .image, .audio, .reminder, .folder, .fileReference] {
            var item = BoardItem(kind: kind, title: "x")
            #expect(!BoardLayout.supportsSizeSteps(item))
            item.size = BoardSize(width: 200, height: 200)
            if !BoardLayout.isResizable(kind) { #expect(sides(BoardLayout.size(of: item)) == sides(BoardLayout.cardSize(for: kind))) }
        }
        for kind in Self.kinds { #expect(!BoardLayout.isResizable(BoardItem(kind: kind, title: "x")), "sem alças") }
    }

    @Test("size(of:) respeita o passo gravado; tamanho que não é um passo volta ao padrão só naquele cartão")
    func storedSizeIsTolerant() {
        var note = BoardItem(kind: .text, title: "n")
        #expect(sides(BoardLayout.size(of: note)) == [120, 150])
        note.size = BoardLayout.size(of: .large, for: note)
        #expect(sides(BoardLayout.size(of: note)) == [150, 188])
        #expect(BoardLayout.sizeStep(of: note) == .large)
        for invalid in [BoardSize(width: 140, height: 170), BoardSize(width: 0, height: 0), BoardSize(width: .nan, height: .infinity)] {
            note.size = invalid
            #expect(sides(BoardLayout.size(of: note)) == [120, 150])
            #expect(BoardLayout.sizeStep(of: note) == .normal)
        }
    }

    @Test("Board.resize grava só passos; Normal e valor inválido limpam o tamanho")
    func boardResize() {
        let note = BoardItem(kind: .text, title: "n")
        var board = Board(items: [note])
        let r1 = board.resize(id: note.id, to: BoardLayout.size(of: .extraLarge, for: note))
        #expect(r1)
        #expect(board.items[0].size == BoardSize(width: 180, height: 225))
        #expect(board.requiredFormatVersion >= 11)
        let r2 = board.resize(id: note.id, to: BoardLayout.size(of: .extraLarge, for: note))
        #expect(!r2, "mesmo tamanho não muda nada")
        let r3 = board.resize(id: note.id, to: BoardSize(width: 999, height: 3))
        #expect(r3)
        #expect(board.items[0].size == nil, "valor que não é passo vira o padrão")
        _ = board.resize(id: note.id, to: BoardLayout.size(of: .large, for: note))
        let r4 = board.resize(id: note.id, to: BoardLayout.size(of: .normal, for: note))
        #expect(r4)
        #expect(board.items[0].size == nil)
        let photoless = BoardItem(kind: .audio, title: "a")
        var other = Board(items: [photoless])
        let r5 = other.resize(id: photoless.id, to: BoardSize(width: 300, height: 100))
        #expect(!r5, "tipo sem passos não muda")
    }

    @Test("Cartão sem tamanho grava os mesmos bytes de antes")
    func bytesWithoutSize() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let note = BoardItem(kind: .text, title: "n")
        var board = Board(items: [note])
        let before = try encoder.encode(board.items)
        #expect(!(String(decoding: before, as: UTF8.self).contains("\"size\"")))
        _ = board.resize(id: note.id, to: BoardLayout.size(of: .large, for: note))
        _ = board.resize(id: note.id, to: nil)
        #expect(try encoder.encode(board.items) == before, "o cartão volta aos mesmos bytes, sem a chave size")
    }
}

@Suite("Passo marcado no menu Tamanho")
struct ExactSizeStepTests {
    @Test("Tamanho guardado que não é um passo exato não marca nenhum, para Normal poder limpá-lo")
    func inexactSizeMarksNothing() {
        var note = BoardItem(kind: .text, title: "x")
        #expect(BoardLayout.exactSizeStep(of: note) == .normal)
        note.size = BoardLayout.size(of: .large, for: note)
        #expect(BoardLayout.exactSizeStep(of: note) == .large)
        note.size = BoardSize(width: 187, height: 241)
        // O desenho mostra Normal (`sizeStep`), mas o menu não pode marcá-lo: o valor do Picker não mudaria ao escolhê-lo.
        #expect(BoardLayout.sizeStep(of: note) == .normal)
        #expect(BoardLayout.exactSizeStep(of: note) == nil)
    }
}
