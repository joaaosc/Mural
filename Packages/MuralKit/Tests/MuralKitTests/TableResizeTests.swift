import Foundation
import Testing

@testable import MuralKit

/// O cartão de tabela muda de tamanho pelos cantos, para mostrar mais células, até o limite do mural.
@Suite("Tabela: tamanho do cartão")
struct TableResizeTests {
    private func card(_ size: BoardSize? = nil, at position: BoardPoint = BoardPoint(x: 1_000, y: 1_000)) -> BoardItem {
        var item = BoardItem(
            kind: .table, title: "Vendas", position: position,
            table: TableSnapshot(columns: [.init(name: "a")], rows: [[.number(1)]]))
        item.size = size
        return item
    }

    private func size(_ item: BoardItem) -> BoardSize {
        let size = BoardLayout.size(of: item)
        return BoardSize(width: size.width, height: size.height)
    }

    @Test("A tabela tem alças e aceita qualquer tamanho entre o menor e o maior; os três passos antigos continuam valendo")
    func freeSize() {
        #expect(BoardLayout.isResizable(card()) && BoardLayout.supportsSizeSteps(card()) == false)
        #expect(size(card()) == BoardSize(width: 240, height: 240))
        for old in [300.0, 360] { #expect(size(card(BoardSize(width: old, height: old))) == BoardSize(width: old, height: old)) }
        #expect(size(card(BoardSize(width: 613, height: 251))) == BoardSize(width: 613, height: 251))
        #expect(size(card(BoardSize(width: 9_000, height: 9_000))) == BoardLayout.maximumTableSize)
        #expect(size(card(BoardSize(width: 1, height: -4))) == BoardLayout.minimumTableSize)
        #expect(size(card(BoardSize(width: .nan, height: .infinity))) == BoardLayout.minimumTableSize)
        #expect(BoardLayout.tablePresetSizes.allSatisfy { size(card($0)) == $0 })
    }

    @Test("O mural grava o tamanho, volta ao padrão sem deixar rastro e guarda o valor no arquivo")
    func boardKeepsTheSize() throws {
        let item = card()
        var board = Board(items: [item])
        let wanted = BoardSize(width: 720, height: 480)
        let changed = board.resize(id: item.id, to: wanted)
        #expect(changed && board.items[0].size == wanted)
        let reopened = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
        #expect(reopened.items[0].size == wanted && reopened.items[0].table == item.table)
        let restored = board.resize(id: item.id, to: BoardSize(width: 240, height: 240))
        #expect(restored && board.items[0].size == nil)
    }

    @Test("Arrastos ao acaso por qualquer canto: sempre dentro dos limites, em pontos inteiros e com o canto oposto parado")
    func randomDrags() {
        var generator = SystemRandomNumberGenerator()
        var broken: [String] = []
        for _ in 0..<20_000 {
            let start = BoardSize(
                width: .random(in: 160...960, using: &generator).rounded(), height: .random(in: 120...720, using: &generator).rounded())
            let origin = BoardPoint(
                x: .random(in: 0...3_000, using: &generator).rounded(), y: .random(in: 0...3_000, using: &generator).rounded())
            let item = card(start, at: origin)
            let corner = ResizeCorner.allCases.randomElement(using: &generator)!
            let delta = (Double.random(in: -5_000...5_000, using: &generator), Double.random(in: -5_000...5_000, using: &generator))
            let keeps = Bool.random(using: &generator)
            let frame = BoardLayout.resizedFrame(
                of: item, corner: corner, deltaWidth: delta.0, deltaHeight: delta.1, keepingProportion: keeps)
            let isBounded =
                (160...960).contains(frame.size.width) && (120...720).contains(frame.size.height)
                && frame.size.width == frame.size.width.rounded() && frame.size.height == frame.size.height.rounded()
            let isAnchored =
                (corner.isLeading ? frame.origin.x + frame.size.width == origin.x + start.width : frame.origin.x == origin.x)
                && (corner.isTop ? frame.origin.y + frame.size.height == origin.y + start.height : frame.origin.y == origin.y)
            if !isBounded || !isAnchored { broken.append("\(corner) \(origin) \(start) \(delta) \(keeps) → \(frame)") }
        }
        #expect(broken.isEmpty, "\(broken.count) quebrados: \(broken.prefix(3))")
    }
}
