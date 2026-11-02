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

    /// Caixa que contém o cartão já inclinado, relativa ao canto de cima à esquerda da prévia.
    private func rotatedBounds(of tile: FolderPeekPlacement.Tile) -> BoardRect {
        let radians = tile.rotation * .pi / 180
        let halfWidth = (tile.frame.width * abs(cos(radians)) + tile.frame.height * abs(sin(radians))) / 2
        let halfHeight = (tile.frame.width * abs(sin(radians)) + tile.frame.height * abs(cos(radians))) / 2
        let centerX = tile.frame.x + tile.frame.width / 2
        let centerY = tile.frame.y + tile.frame.height / 2
        return BoardRect(x: centerX - halfWidth, y: centerY - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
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

    @Test("Perto do pé da janela, a prévia abre em cima só se embaixo não couber")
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

    @Test("Nos quatro lados, os quatro cantos girados de cada cartão do leque ficam dentro do quadro da prévia")
    func fanCornersStayInsideFrame() {
        for count in 2...4 {
            let children = (0..<count).map { _ in child(.image) }
            for side in FolderPeekPlacement.Side.allCases {
                let laid = FolderPeekLayout.layout(children, as: .fan, side: side, spacing: FolderPeekLayout.spacing)
                #expect(laid.tiles.count == count)
                for tile in laid.tiles {
                    let radians = tile.rotation * .pi / 180
                    let centerX = tile.frame.x + tile.frame.width / 2
                    let centerY = tile.frame.y + tile.frame.height / 2
                    for (dx, dy) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
                        let px = dx * tile.frame.width / 2
                        let py = dy * tile.frame.height / 2
                        let x = centerX + px * cos(radians) - py * sin(radians)
                        let y = centerY + px * sin(radians) + py * cos(radians)
                        #expect(x >= -1e-9 && x <= laid.size.width + 1e-9, "x do canto em \(side), \(count) cartões")
                        #expect(y >= -1e-9 && y <= laid.size.height + 1e-9, "y do canto em \(side), \(count) cartões")
                    }
                }
            }
        }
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
                        #expect(absolute(placement, folder: box).overlapArea(with: box) < 1e-6, "pasta em (\(x), \(y))")
                        #expect(placement.tiles.count == children.count, "pasta em (\(x), \(y))")
                        // A pasta, relativa a si mesma, começa em (0, 0): cada cartão (já inclinado) fica fora dela.
                        let own = BoardRect(x: 0, y: 0, width: box.width, height: box.height)
                        for tile in placement.tiles {
                            let bounds = rotatedBounds(of: tile).offsetBy(dx: placement.frame.x, dy: placement.frame.y)
                            #expect(bounds.overlapArea(with: own) < 1e-6, "cartão da pasta em (\(x), \(y))")
                        }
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

    @Test("Pasta vazia não tem cartões, mas o aviso ocupa um tamanho nominal e abre à direita com espaço")
    func emptyChildren() {
        let placement = place([], folder: folder(x: 400, y: 300), visible: roomy)
        #expect(placement.tiles.isEmpty)
        #expect(placement.frame.width == FolderPeekLayout.emptySize.width)
        #expect(placement.frame.height == FolderPeekLayout.emptySize.height)
        #expect(placement.side == .trailing)
    }

    @Test("O aviso de pasta vazia vira para a esquerda perto da borda direita e desliza perto do pé")
    func emptyFolderFlipsAndSlides() {
        let box = folder(x: 400, y: 300)
        let nearRight = place([], folder: box, visible: BoardRect(x: 0, y: 0, width: 520 + trailingGap + 100, height: 1_500))
        #expect(nearRight.side == .leading)
        #expect(nearRight.frame.maxX == -FolderPeekLayout.sideGap)
        let bottom = place([], folder: folder(x: 400, y: 500), visible: BoardRect(x: 0, y: 0, width: 2_000, height: 600))
        let frame = absolute(bottom, folder: folder(x: 400, y: 500))
        #expect(bottom.side == .trailing)
        #expect(frame.maxY <= 600)
        #expect(frame.maxY >= 660 - 160 + FolderPeekLayout.emptySize.height, "continua de frente para a pasta")
    }

    @Test("Esquerda perde menos que embaixo: levemente cortada ainda ganha de uma prévia inteira embaixo")
    func leadingBeatsVerticalWhenBarelyCut() {
        let box = folder(x: 400, y: 300)
        // À direita só cabem 50 pt; a fileira de 324 pt abre à esquerda em x de 62 a 386, 1,5 % fora do visível.
        let placement = place(mixed(), folder: box, visible: BoardRect(x: 67, y: 0, width: 527 - 67, height: 1_500))
        // 0,985 - 0,03 supera 1 - 0,05 de embaixo (com o desconto antigo de 0,05 para os dois, embaixo ganharia).
        #expect(placement.side == .leading && placement.arrangement == .row)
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
