import Foundation
import Testing

@testable import MuralKit

@Suite("Posição e forma da prévia de pasta")
struct FolderPeekLayoutTests {
    /// O vão à direita da pasta no app: o leque dela (43 pt) mais 14 pt.
    private let trailingGap = 57.0
    /// Uma janela grande, com o mural todo à vista.
    private let roomy = BoardRect(x: 0, y: 0, width: 2_000, height: 1_500)

    private func folder(x: Double, y: Double) -> BoardRect {
        BoardRect(x: x, y: y, width: 120, height: 160)
    }

    /// Um filho no tamanho da prévia (0,8 do tamanho padrão do tipo).
    private func child(_ kind: ItemKind) -> FolderPeekLayout.Child {
        let size = BoardLayout.cardSize(for: kind)
        return FolderPeekLayout.Child(
            id: UUID(), size: BoardSize(width: size.width * FolderPeekLayout.tileScale, height: size.height * FolderPeekLayout.tileScale))
    }

    /// Nota, foto e post-it: tamanhos diferentes, a fileira é a forma natural.
    private func mixed() -> [FolderPeekLayout.Child] {
        [child(.text), child(.image), child(.sticky)]
    }

    private func place(
        _ children: [FolderPeekLayout.Child], folder: BoardRect, visible: BoardRect, obstacles: [BoardRect] = []
    ) -> FolderPeekPlacement {
        FolderPeekLayout.placement(
            folder: folder, children: children, visible: visible, obstacles: obstacles, trailingGap: trailingGap)
    }

    /// Quadro da prévia em pontos do mural.
    private func absolute(_ placement: FolderPeekPlacement, folder: BoardRect) -> BoardRect {
        placement.frame.offsetBy(dx: folder.x, dy: folder.y)
    }

    @Test("Com espaço, a prévia abre à direita em fileira, alinhada ao topo da pasta, como antes")
    func trailingRowWithRoom() {
        let children = mixed()
        let placement = place(children, folder: folder(x: 400, y: 300), visible: roomy)
        #expect(placement.side == .trailing)
        #expect(placement.arrangement == .row)
        #expect(placement.frame == BoardRect(x: 120 + trailingGap, y: 0, width: 96 + 120 + 88 + 20, height: 152))
        #expect(placement.tiles.map(\.id) == children.map(\.id))
        #expect(placement.tiles.map(\.frame.x) == [0, 106, 236])
        #expect(placement.tiles.allSatisfy { $0.frame.y == 0 && $0.rotation == 0 })
    }

    @Test("Perto da borda direita da janela, a prévia vira para a esquerda da pasta")
    func flipsToLeadingNearRightEdge() {
        let placement = place(mixed(), folder: folder(x: 1_700, y: 300), visible: BoardRect(x: 0, y: 0, width: 1_900, height: 1_500))
        #expect(placement.side == .leading)
        #expect(placement.arrangement == .row)
        #expect(placement.frame.maxX == -FolderPeekLayout.sideGap)
        #expect(placement.frame.y == 0)
    }

    @Test("Sem espaço nos lados, a prévia desce para baixo da pasta")
    func goesBelowWhenSidesAreTight() {
        let tight = BoardRect(x: 250, y: 0, width: 200, height: 1_500)
        let box = folder(x: 290, y: 100)
        let placement = place(mixed(), folder: box, visible: tight)
        #expect(placement.side == .below)
        #expect(placement.frame.y == 160 + FolderPeekLayout.sideGap)
        let frame = absolute(placement, folder: box)
        #expect(frame.minX >= tight.minX && frame.maxX <= tight.maxX, "a prévia cabe inteira na largura visível")
    }

    @Test("Perto do topo da janela, a prévia abre em cima só se embaixo não couber")
    func goesAboveWhenBelowIsCut() {
        let tight = BoardRect(x: 250, y: 0, width: 200, height: 700)
        let box = folder(x: 290, y: 500)
        let placement = place(mixed(), folder: box, visible: tight)
        #expect(placement.side == .above)
        #expect(placement.frame.maxY == -FolderPeekLayout.sideGap)
    }

    @Test("Cinco PDFs do mesmo tamanho, com altura visível, viram coluna")
    func columnForSameSizedDocuments() {
        let children = (0..<5).map { _ in child(.pdf) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .column)
        #expect(placement.side == .trailing)
        #expect(placement.frame.width == 96)
        #expect(placement.frame.height == 5 * 120 + 4 * FolderPeekLayout.spacing)
        #expect(placement.tiles.map(\.frame.y) == [0, 130, 260, 390, 520])
    }

    @Test("Cinco PDFs numa janela baixa viram grade")
    func gridWhenColumnIsTooTall() {
        let children = (0..<5).map { _ in child(.pdf) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: BoardRect(x: 0, y: 0, width: 2_000, height: 500))
        #expect(placement.arrangement == .grid(columns: 3))
    }

    @Test("Sete fotos ficam numa grade de 3 × 3, a mais nova em cima à esquerda")
    func gridForSevenPhotos() {
        let children = (0..<7).map { _ in child(.image) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 3))
        #expect(placement.side == .trailing)
        #expect(placement.frame.width == 3 * 120 + 2 * FolderPeekLayout.spacing)
        #expect(placement.frame.height == 3 * 152 + 2 * FolderPeekLayout.spacing)
        #expect(placement.tiles[0].id == children[0].id)
        #expect(placement.tiles[0].frame.x == 0 && placement.tiles[0].frame.y == 0)
        #expect(placement.tiles[6].frame.x == 0 && placement.tiles[6].frame.y == 2 * 162)
    }

    @Test("Três fotos do mesmo tamanho abrem em leque: cada uma anda e gira mais que a anterior")
    func fanForFewSameSized() {
        let children = (0..<3).map { _ in child(.image) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .fan)
        #expect(placement.side == .trailing)
        let tiles = placement.tiles
        #expect(tiles.map(\.id) == children.map(\.id))
        #expect(tiles[0].rotation == 0)
        #expect(abs(tiles[1].rotation) < abs(tiles[2].rotation))
        #expect(tiles[0].frame.x < tiles[1].frame.x && tiles[1].frame.x < tiles[2].frame.x)
        #expect(tiles[0].frame.y < tiles[1].frame.y && tiles[1].frame.y < tiles[2].frame.y)
        // O quadro da prévia contém os cartões inclinados.
        #expect(tiles.allSatisfy { $0.frame.x >= 0 && $0.frame.maxX <= placement.frame.width })
    }

    @Test("A prévia nunca cobre a pasta, em nenhuma posição da janela")
    func neverCoversFolder() {
        let sets: [[FolderPeekLayout.Child]] = [
            mixed(), (0..<3).map { _ in child(.image) }, (0..<5).map { _ in child(.pdf) }, (0..<9).map { _ in child(.image) },
            [child(.video)],
        ]
        let visible = BoardRect(x: 0, y: 0, width: 900, height: 700)
        for children in sets {
            for x in stride(from: -100.0, through: 900, by: 125) {
                for y in stride(from: -100.0, through: 700, by: 100) {
                    let box = folder(x: x, y: y)
                    for gap in [0.0, trailingGap] {
                        let placement = FolderPeekLayout.placement(
                            folder: box, children: children, visible: visible, obstacles: [], trailingGap: gap)
                        #expect(absolute(placement, folder: box).overlapArea(with: box) == 0, "pasta em (\(x), \(y))")
                    }
                }
            }
        }
    }

    @Test("Um cartão vizinho à direita empurra a prévia para o outro lado")
    func obstacleWeighs() {
        let box = folder(x: 800, y: 300)
        let free = place(mixed(), folder: box, visible: roomy)
        #expect(free.side == .trailing)
        let neighbour = absolute(free, folder: box)
        let blocked = place(mixed(), folder: box, visible: roomy, obstacles: [neighbour])
        #expect(blocked.side != .trailing)
        #expect(absolute(blocked, folder: box).overlapArea(with: neighbour) == 0)
    }

    @Test("Perto do pé da janela, a prévia sobe ao longo da pasta para caber")
    func slidesAlongFolderToFit() {
        let children = (0..<7).map { _ in child(.image) }
        let visible = BoardRect(x: 0, y: 0, width: 2_000, height: 700)
        let box = folder(x: 400, y: 500)
        let placement = place(children, folder: box, visible: visible)
        let frame = absolute(placement, folder: box)
        #expect(placement.side == .trailing)
        #expect(frame.maxY <= visible.maxY)
        #expect(frame.maxY >= box.maxY, "continua de frente para a pasta")
    }

    @Test("Pasta vazia devolve prévia vazia")
    func emptyChildren() {
        let placement = place([], folder: folder(x: 400, y: 300), visible: roomy)
        #expect(placement.tiles.isEmpty)
        #expect(placement.frame.isEmpty)
        #expect(placement.side == .trailing)
    }

    @Test("A mesma entrada dá sempre a mesma saída, e o empate fica com a direita")
    func deterministic() {
        let children = mixed()
        let box = folder(x: 900, y: 600)
        let obstacles = [BoardRect(x: 1_100, y: 650, width: 120, height: 150), BoardRect(x: 600, y: 400, width: 150, height: 190)]
        let first = place(children, folder: box, visible: roomy, obstacles: obstacles)
        for _ in 0..<5 {
            #expect(place(children, folder: box, visible: roomy, obstacles: obstacles) == first)
        }
        // Sem janela medida, tudo conta como visível: todos os lados empatariam sem o desconto, e a direita ganha.
        let unmeasured = place(children, folder: box, visible: .zero)
        #expect(unmeasured.side == .trailing && unmeasured.arrangement == .row)
    }
}
