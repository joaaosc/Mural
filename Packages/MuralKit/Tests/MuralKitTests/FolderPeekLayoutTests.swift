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
        BoardRect(x: x, y: y, width: 120, height: 120)
    }

    /// Um filho no tamanho da prévia (0,8 do tamanho padrão do tipo). O post-it é compacto, como no app.
    private func child(_ kind: ItemKind) -> FolderPeekLayout.Child {
        let size = BoardLayout.cardSize(for: kind)
        return FolderPeekLayout.Child(
            id: UUID(),
            size: BoardSize(width: size.width * FolderPeekLayout.tileScale, height: size.height * FolderPeekLayout.tileScale),
            isCompact: kind == .sticky)
    }

    /// Nota e livro: tamanhos diferentes (192 × 192 e 96 × 144), a fileira é a forma natural.
    private func pair() -> [FolderPeekLayout.Child] {
        [child(.text), child(.book)]
    }

    /// Nota, livro e post-it: três cartões, então a grade é a forma natural.
    private func mixed() -> [FolderPeekLayout.Child] {
        [child(.text), child(.book), child(.sticky)]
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

    /// `true` quando `inner` está inteiro dentro de `outer`.
    private func contains(_ outer: BoardRect, _ inner: BoardRect) -> Bool {
        inner.minX >= outer.minX - 1e-9 && inner.maxX <= outer.maxX + 1e-9 && inner.minY >= outer.minY - 1e-9
            && inner.maxY <= outer.maxY + 1e-9
    }

    @Test("Com espaço, dois cartões diferentes abrem à direita em fileira, alinhados ao topo da pasta")
    func trailingRowWithRoom() {
        let children = pair()
        let placement = place(children, folder: folder(x: 400, y: 300), visible: roomy)
        #expect(placement.side == .trailing)
        #expect(placement.arrangement == .row)
        #expect(placement.frame == BoardRect(x: 120 + trailingGap, y: 0, width: 192 + 96 + 10, height: 192))
        #expect(placement.tiles.map(\.id) == children.map(\.id))
        #expect(placement.tiles.map(\.frame.x) == [0, 202])
        #expect(placement.tiles.allSatisfy { $0.frame.y == 0 && $0.rotation == 0 })
    }

    @Test("Perto da borda direita da janela, a prévia vira para a esquerda da pasta")
    func flipsToLeadingNearRightEdge() {
        let placement = place(pair(), folder: folder(x: 1_700, y: 300), visible: BoardRect(x: 0, y: 0, width: 1_900, height: 1_500))
        #expect(placement.side == .leading)
        #expect(placement.arrangement == .row)
        #expect(placement.frame.maxX == -FolderPeekLayout.sideGap)
        #expect(placement.frame.y == 0)
    }

    @Test("Sem espaço nos lados, a prévia desce para baixo da pasta")
    func goesBelowWhenSidesAreTight() {
        // A grade de 2 colunas tem 394 pt: a janela de 450 pt não deixa espaço à direita nem à esquerda da pasta.
        let tight = BoardRect(x: 250, y: 0, width: 450, height: 1_500)
        let box = folder(x: 290, y: 100)
        let placement = place(mixed(), folder: box, visible: tight)
        #expect(placement.side == .below)
        #expect(placement.frame.y == 120 + FolderPeekLayout.sideGap)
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

    @Test("Cinco PDFs do mesmo tamanho abrem em grade de 3 colunas, e não em coluna")
    func gridForFiveSameSizedDocuments() {
        let children = (0..<5).map { _ in child(.pdf) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 3))
        #expect(placement.side == .trailing)
        #expect(placement.frame.width == 3 * 192 + 2 * FolderPeekLayout.spacing)
        #expect(placement.frame.height == 2 * 192 + FolderPeekLayout.spacing)
        #expect(placement.tiles.map(\.frame.x) == [0, 202, 404, 0, 202])
        #expect(placement.tiles.map(\.frame.y) == [0, 0, 0, 202, 202])
    }

    @Test("A altura da janela não troca a grade por outra forma")
    func shortWindowKeepsTheGrid() {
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
        #expect(placement.frame.width == 3 * 192 + 2 * FolderPeekLayout.spacing)
        #expect(placement.frame.height == 3 * 192 + 2 * FolderPeekLayout.spacing)
        #expect(placement.tiles[0].id == children[0].id)
        #expect(placement.tiles[0].frame.x == 0 && placement.tiles[0].frame.y == 0)
        #expect(placement.tiles[6].frame.x == 0 && placement.tiles[6].frame.y == 2 * 202)
    }

    @Test("Três ou mais cartões abrem em grade, com ceil(√células) colunas")
    func threeOrMoreOpenAsGrid() {
        let expectedColumns = [3: 2, 4: 2, 5: 3, 6: 3, 7: 3, 8: 3, 9: 3]
        for (count, columns) in expectedColumns {
            let children = (0..<count).map { _ in child(.image) }
            let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
            #expect(placement.arrangement == .grid(columns: columns), "\(count) cartões")
            #expect(placement.tiles.map(\.id) == children.map(\.id), "\(count) cartões, na ordem recebida")
            #expect(placement.tiles.allSatisfy { $0.rotation == 0 }, "\(count) cartões: só o leque inclina")
        }
    }

    @Test("Um cartão abre em fileira, e dois diferentes também; dois iguais podem manter o leque")
    func oneOrTwoKeepRowOrFan() {
        let single = place([child(.video)], folder: folder(x: 400, y: 100), visible: roomy)
        #expect(single.arrangement == .row)
        #expect(single.frame.width == 192 && single.frame.height == 192)
        #expect(place(pair(), folder: folder(x: 400, y: 100), visible: roomy).arrangement == .row)
        #expect(place([child(.image), child(.image)], folder: folder(x: 400, y: 100), visible: roomy).arrangement == .fan)
    }

    @Test("A coluna não aparece mais: nem com muitos cartões iguais numa janela baixa")
    func columnIsGone() {
        for count in 1...9 {
            for height in [300.0, 500, 1_500] {
                let children = (0..<count).map { _ in child(.pdf) }
                let visible = BoardRect(x: 0, y: 0, width: 2_000, height: height)
                let placement = place(children, folder: folder(x: 400, y: 100), visible: visible)
                if count >= 3 {
                    guard case .grid(let columns) = placement.arrangement else {
                        Issue.record("\(count) cartões deveriam abrir em grade, abriram em \(placement.arrangement)")
                        continue
                    }
                    #expect(columns >= 2, "\(count) cartões em janela de \(height) pt")
                }
                if count >= 2 {
                    #expect(Set(placement.tiles.map(\.frame.x)).count > 1, "\(count) cartões não ficam todos na mesma coluna")
                }
            }
        }
    }

    @Test("Dois post-its dividem uma célula da grade, um em cima do outro")
    func twoStickiesShareOneCell() {
        let children = [child(.image), child(.sticky), child(.sticky)]
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 2))
        let photo = placement.tiles[0].frame
        let first = placement.tiles[1].frame
        let second = placement.tiles[2].frame
        // A foto preenche a primeira célula; os dois post-its, a segunda: quadrados de lado min(largura, (altura − espaço) / 2).
        let cell = BoardRect(x: photo.maxX + FolderPeekLayout.spacing, y: 0, width: photo.width, height: photo.height)
        let side = min(photo.width, (photo.height - FolderPeekLayout.spacing) / 2)
        #expect(first == BoardRect(x: cell.x, y: 0, width: side, height: side))
        #expect(second == BoardRect(x: cell.x, y: side + FolderPeekLayout.spacing, width: side, height: side))
        #expect(contains(cell, first) && contains(cell, second))
        #expect(first.overlapArea(with: second) == 0)
        #expect(placement.frame.width == 2 * photo.width + FolderPeekLayout.spacing)
        #expect(placement.frame.height == photo.height)
    }

    @Test("Um post-it sozinho vai para o fim e ocupa a metade de cima da sua célula")
    func loneStickyTakesTheTopHalf() {
        let children = [child(.image), child(.sticky), child(.image)]
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 2))
        let photo = placement.tiles[0].frame
        let side = min(photo.width, (photo.height - FolderPeekLayout.spacing) / 2)
        #expect(placement.tiles[1].id == children[2].id, "as fotos mantêm a ordem relativa")
        let below = BoardRect(x: photo.maxX + FolderPeekLayout.spacing, y: 0, width: photo.width, height: photo.height)
        #expect(placement.tiles[1].frame == below)
        #expect(placement.tiles[2].id == children[1].id, "o post-it vai para o fim")
        #expect(
            placement.tiles[2].frame == BoardRect(x: 0, y: photo.height + FolderPeekLayout.spacing, width: side, height: side))
    }

    @Test("Post-its separados por fotos terminam juntos, no fim, e a grade tem menos células")
    func separatedStickiesEndTogether() {
        let photos = [child(.image), child(.image), child(.image)]
        let children = [photos[0], child(.sticky), photos[1], child(.sticky), photos[2]]
        let cells = FolderPeekLayout.cells(of: children)
        #expect(cells.count == 4, "3 fotos + 1 célula de post-its")
        #expect(cells.last?.count == 2 && cells.last?.allSatisfy(\.isCompact) == true)
        #expect(cells.dropLast().flatMap { $0 }.map(\.id) == photos.map(\.id))
        // Antes, cada post-it separado tinha a sua célula: 5 células.
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 2))
        #expect(placement.frame.height == 2 * 192 + FolderPeekLayout.spacing)
    }

    @Test("Com 1, 2, 3, 4 e 5 post-its: até 2 empilhados, 3 ou mais em 2×2 com a mesma medida")
    func stickyCellsBySize() {
        for count in 1...5 {
            let children = [child(.image), child(.image)] + (0..<count).map { _ in child(.sticky) }
            let cells = FolderPeekLayout.cells(of: children)
            let stickyCells = cells.filter { $0[0].isCompact }
            let expected: [Int] =
                switch count {
                case 1: [1]
                case 2: [2]
                case 3: [3]
                case 4: [4]
                default: [4, 1]
                }
            #expect(stickyCells.map(\.count) == expected)
            let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
            let photo = placement.tiles[0].frame
            let stickies = Array(placement.tiles.dropFirst(2))
            #expect(stickies.map(\.id) == children.dropFirst(2).map(\.id))
            let spacing = FolderPeekLayout.spacing
            let side =
                count >= 3
                ? min((photo.width - spacing) / 2, (photo.height - spacing) / 2)
                : min(photo.width, (photo.height - spacing) / 2)
            #expect(stickies.allSatisfy { $0.frame.width == side && $0.frame.height == side })
            for (index, tile) in placement.tiles.enumerated() {
                for other in placement.tiles[(index + 1)...] {
                    #expect(tile.frame.overlapArea(with: other.frame) == 0)
                }
            }
            if count >= 3 {
                // Os dois primeiros ficam lado a lado, o terceiro embaixo do primeiro.
                #expect(stickies[1].frame.x == stickies[0].frame.maxX + spacing)
                #expect(stickies[1].frame.y == stickies[0].frame.y)
                #expect(stickies[2].frame.y == stickies[0].frame.maxY + spacing)
            }
        }
    }

    @Test("Os cartões grandes preenchem a célula do maior deles, e a grade fica regular")
    func largeCardsFillTheCell() {
        let placement = place(mixed(), folder: folder(x: 400, y: 100), visible: roomy)
        // A nota (192 × 192) e o livro (96 × 144) têm a célula da nota.
        #expect(placement.tiles[0].frame == BoardRect(x: 0, y: 0, width: 192, height: 192))
        #expect(placement.tiles[1].frame == BoardRect(x: 202, y: 0, width: 192, height: 192))
        #expect(placement.frame.width == 2 * 192 + FolderPeekLayout.spacing)
        #expect(placement.frame.height == 2 * 192 + FolderPeekLayout.spacing)
    }

    @Test("Um post-it nunca ocupa a área de uma foto, e nada se sobrepõe na grade")
    func stickyNeverTakesAPhotoArea() {
        let photo = child(.image)
        let sets: [[FolderPeekLayout.Child]] = [
            [child(.image), child(.sticky), child(.sticky)],
            [child(.sticky), photo, child(.sticky), child(.sticky), child(.text)],
            mixed(),
            (0..<4).map { _ in child(.image) } + (0..<5).map { _ in child(.sticky) },
        ]
        for children in sets {
            let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
            let compact = Dictionary(uniqueKeysWithValues: children.map { ($0.id, $0.isCompact) })
            let stickies = placement.tiles.filter { compact[$0.id] == true }
            let large = placement.tiles.filter { compact[$0.id] == false }
            for sticky in stickies {
                for other in large {
                    #expect(sticky.frame.area <= other.frame.area / 2, "o post-it cabe na metade de uma célula")
                }
            }
            for (index, tile) in placement.tiles.enumerated() {
                for other in placement.tiles[(index + 1)...] {
                    #expect(tile.frame.overlapArea(with: other.frame) == 0, "cartões da grade não se sobrepõem")
                }
            }
        }
    }

    @Test("Só post-its: a célula tem o tamanho do post-it, e cada um ocupa a sua")
    func onlyStickiesUseTheirOwnSize() {
        let children = (0..<4).map { _ in child(.sticky) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .grid(columns: 2))
        #expect(placement.tiles.allSatisfy { $0.frame.width == 96 && $0.frame.height == 96 })
        #expect(placement.frame.width == 2 * 96 + FolderPeekLayout.spacing)
        #expect(placement.frame.height == 2 * 96 + FolderPeekLayout.spacing)
    }

    @Test("Duas fotos do mesmo tamanho abrem em leque: a segunda anda e gira mais que a primeira")
    func fanForTwoSameSized() {
        let children = (0..<2).map { _ in child(.image) }
        let placement = place(children, folder: folder(x: 400, y: 100), visible: roomy)
        #expect(placement.arrangement == .fan)
        #expect(placement.side == .trailing)
        let tiles = placement.tiles
        #expect(tiles.map(\.id) == children.map(\.id))
        #expect(tiles[0].rotation == 0)
        #expect(abs(tiles[1].rotation) > 0)
        #expect(tiles[0].frame.x < tiles[1].frame.x)
        #expect(tiles[0].frame.y < tiles[1].frame.y)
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
            mixed(), pair(), (0..<3).map { _ in child(.image) }, (0..<5).map { _ in child(.pdf) }, (0..<9).map { _ in child(.image) },
            [child(.image), child(.sticky), child(.sticky)], (0..<4).map { _ in child(.sticky) }, [child(.video)],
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
        #expect(frame.maxY >= 500 + FolderPeekLayout.emptySize.height, "continua de frente para a pasta")
    }

    @Test("Esquerda perde menos que embaixo: levemente cortada ainda ganha de uma prévia inteira embaixo")
    func leadingBeatsVerticalWhenBarelyCut() {
        let box = folder(x: 400, y: 300)
        // À direita só cabem 7 pt; a fileira de 298 pt abre à esquerda em x de 88 a 386, 1,5 % fora do visível.
        let placement = place(pair(), folder: box, visible: BoardRect(x: 92.5, y: 0, width: 527 - 92.5, height: 1_500))
        // 0,985 - 0,03 supera 1 - 0,05 de embaixo (com o desconto antigo de 0,05 para os dois, embaixo ganharia).
        #expect(placement.side == .leading && placement.arrangement == .row)
    }

    @Test("A mesma entrada dá sempre a mesma saída, e o empate fica com a direita")
    func deterministic() {
        let box = folder(x: 900, y: 600)
        let obstacles = [BoardRect(x: 1_100, y: 650, width: 120, height: 150), BoardRect(x: 600, y: 400, width: 150, height: 190)]
        for children in [pair(), mixed()] {
            let first = place(children, folder: box, visible: roomy, obstacles: obstacles)
            for _ in 0..<5 {
                #expect(place(children, folder: box, visible: roomy, obstacles: obstacles) == first)
            }
        }
        // Sem janela medida, tudo conta como visível: todos os lados empatariam sem o desconto, e a direita ganha.
        let unmeasuredRow = place(pair(), folder: box, visible: .zero)
        #expect(unmeasuredRow.side == .trailing && unmeasuredRow.arrangement == .row)
        let unmeasuredGrid = place(mixed(), folder: box, visible: .zero)
        #expect(unmeasuredGrid.side == .trailing && unmeasuredGrid.arrangement == .grid(columns: 2))
    }
}
