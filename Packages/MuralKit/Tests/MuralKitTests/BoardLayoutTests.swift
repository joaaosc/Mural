import Foundation
import Testing

@testable import MuralKit

@Suite("Posição de cartões novos")
struct BoardLayoutTests {
    @Test("Mural vazio usa a origem")
    func emptyBoard() {
        #expect(BoardLayout.freePosition(for: .sticky, avoiding: []) == BoardPoint(x: 80, y: 80))
    }

    @Test("Sem vaga em todo o mural, a posição de reserva fica dentro dos limites dele")
    func fallbackPositionStaysWithinBoardLimits() {
        // Um obstáculo do tamanho do mural tapa todas as vagas; os pequenos só fazem a conta da reserva passar do limite.
        let huge: (BoardPoint, (width: Double, height: Double)) = (
            BoardPoint(x: -10_000, y: -10_000), (width: 3_000_000, height: 3_000_000)
        )
        let small: (BoardPoint, (width: Double, height: Double)) = (BoardPoint(x: 0, y: 0), (width: 1, height: 1))
        let extra = [huge] + Array(repeating: small, count: 26_000)

        let position = BoardLayout.importPositions(
            sizes: [(width: 100, height: 100)], anchor: nil, avoiding: [], alsoAvoiding: extra)[0]

        #expect(position.y <= BoardLayout.maximumCoordinate)
        #expect(position == BoardLayout.withinLimits(position))
    }

    @Test("Cartão novo não se sobrepõe aos existentes")
    func avoidsOverlap() {
        let board = SampleBoard.make()
        let p = BoardLayout.freePosition(for: .image, avoiding: board.rootItems)
        let size = BoardLayout.cardSize(for: .image)
        for other in board.rootItems {
            let s = BoardLayout.cardSize(for: other.kind)
            #expect(!BoardLayout.overlaps(p, size, other.position, s, gap: 0), "colide com \(other.title)")
        }
    }

    @Test("Área ocupada vai até a borda do cartão mais distante")
    func extentReachesFarthestCard() {
        #expect(BoardLayout.extent(of: []) == (width: 0, height: 0))
        let item = BoardItem(kind: .sticky, title: "x", position: BoardPoint(x: 100, y: 50))
        let size = BoardLayout.cardSize(for: .sticky)
        let extent = BoardLayout.extent(of: [item])
        #expect(extent.width == 100 + size.width && extent.height == 50 + size.height)
    }

    @Test("Centro e limites de mural vazio")
    func emptyBoardCenterAndBounds() {
        #expect(BoardLayout.bounds(of: []) == nil)
        #expect(BoardLayout.center(of: []) == .zero)
    }

    @Test("Coordenadas inválidas e passo extremo não causam trap")
    func clampsNonFiniteCoordinatesAndGridInputs() {
        #expect(BoardLayout.clamped(BoardPoint(x: .infinity, y: -.infinity)) == BoardPoint(x: 0, y: -1_638))
        #expect(
            BoardLayout.clamped(BoardPoint(x: Double.greatestFiniteMagnitude, y: -.greatestFiniteMagnitude))
                == BoardPoint(x: BoardLayout.maximumCoordinate, y: BoardLayout.minimumCoordinate.rounded()))
        #expect(
            BoardLayout.freePosition(for: .sticky, avoiding: [], origin: BoardPoint(x: .infinity, y: .nan), step: .infinity)
                == BoardPoint(x: 0, y: 0))
    }

    @Test("Centro e limites calculados a partir dos cartões")
    func centerAndBoundsFromItems() {
        // Sticky tem tamanho (120, 120)
        let a = BoardItem(kind: .sticky, title: "a", position: BoardPoint(x: 100, y: 50))
        let boundsA = BoardLayout.bounds(of: [a])
        #expect(boundsA?.minX == 100)
        #expect(boundsA?.minY == 50)
        #expect(boundsA?.maxX == 220)
        #expect(boundsA?.maxY == 170)
        #expect(BoardLayout.center(of: [a]) == BoardPoint(x: 160, y: 110))

        // Link tem tamanho (240, 240) na posição (300, 200) -> vai até (540, 440)
        let b = BoardItem(kind: .link, title: "b", position: BoardPoint(x: 300, y: 200))
        let boundsBoth = BoardLayout.bounds(of: [a, b])
        #expect(boundsBoth?.minX == 100)
        #expect(boundsBoth?.minY == 50)
        #expect(boundsBoth?.maxX == 540)
        #expect(boundsBoth?.maxY == 440)
        #expect(BoardLayout.center(of: [a, b]) == BoardPoint(x: 320, y: 245))
    }

    @Test("Foto usa a proporção do arquivo; os demais, a do tipo")
    func aspectRatios() {
        var photo = BoardItem(kind: .image, title: "foto")
        #expect(BoardLayout.aspectRatio(for: photo) == 0.75)
        photo.imageMetadata = ImageMetadata(pixelWidth: 1600, pixelHeight: 900, fileSizeBytes: 1, colorProfile: nil, palette: [])
        #expect(BoardLayout.aspectRatio(for: photo) == 1600.0 / 900.0)
        #expect(BoardLayout.aspectRatio(for: BoardItem(kind: .sticky, title: "p")) == 1.25)
    }

    @Test("Foto sem largura nos metadados usa a proporção padrão")
    func zeroWidthImageMetadataUsesFallbackRatio() {
        var photo = BoardItem(kind: .image, title: "foto")
        photo.imageMetadata = ImageMetadata(pixelWidth: 0, pixelHeight: 900, fileSizeBytes: 1, colorProfile: nil, palette: [])
        #expect(BoardLayout.aspectRatio(for: photo) == 0.75)
    }

    @Test("Cartão de app: Mapas com lugar é quadrado e grande, Tempo é médio e os outros são horizontais; o tamanho segue o do item")
    func appLinkSizes() throws {
        func item(_ link: String, title: String = "x") throws -> BoardItem {
            let url = try #require(URL(string: link))
            let draft = try #require(AppLinkClassifier.classify(url, title: title))
            return BoardItem(kind: .appLink, title: title, appLink: draft.snapshot)
        }
        let map = try item("https://maps.apple.com/?ll=1,2&q=Lugar")
        let search = try item("https://maps.apple.com/?q=Lugar")
        let bareMap = try item("https://maps.apple.com/")
        let weather = try item("weather://?lat=1&lng=2&city=Rio")
        let note = try item("applenotes:note/1")
        let book = try item("https://books.apple.com/br/book/dom-casmurro/id548161153")
        func sides(_ size: (width: Double, height: Double)) -> [Double] { [size.width, size.height] }
        #expect(sides(BoardLayout.cardSize(for: map)) == [240, 240] && sides(BoardLayout.size(of: map)) == [240, 240])
        #expect(sides(BoardLayout.cardSize(for: search)) == [240, 240], "geometria fixa 240×240 para lugar com referência")
        #expect(sides(BoardLayout.cardSize(for: bareMap)) == [240, 120], "URL nua sem referência fica compacta")
        #expect(sides(BoardLayout.cardSize(for: weather)) == [240, 240])
        #expect(sides(BoardLayout.cardSize(for: note)) == [240, 120] && sides(BoardLayout.cardSize(for: .appLink)) == [240, 120])
        #expect(sides(BoardLayout.cardSize(for: book)) == [120, 180], "livro: capa em pé")
        #expect(sides(BoardLayout.size(of: book)) == [120, 180])
        #expect(BoardLayout.aspectRatio(for: map) == 1)
        #expect(BoardLayout.aspectRatio(for: note) == 2)
        #expect(BoardLayout.aspectRatio(for: book) == 2.0 / 3.0)
    }

    @Test("Link tem tamanho e proporção próprios")
    func linkSizeAndAspectRatio() {
        let size = BoardLayout.cardSize(for: .link)
        #expect(size.width == 240 && size.height == 240)
        #expect(BoardLayout.aspectRatio(for: BoardItem(kind: .link, title: "apple.com")) == 0.85)
        let link = BoardItem(kind: .link, title: "apple.com", position: BoardPoint(x: 100, y: 50))
        let extent = BoardLayout.extent(of: [link])
        #expect(extent.width == 100 + size.width && extent.height == 50 + size.height)
    }

    @Test("Lote de 300 cartões cai sem nenhum par sobreposto, mesmo depois do disco e da grade de 200 linhas")
    func hugeBatchNeverOverlaps() {
        let sizes = Array(repeating: BoardLayout.cardSize(for: .text), count: 300)
        let positions = BoardLayout.importPositions(sizes: sizes, anchor: BoardPoint(x: 500, y: 400), avoiding: [])
        #expect(positions.count == 300)
        for (index, position) in positions.enumerated() {
            #expect(abs(position.y) <= BoardLayout.maximumCoordinate)
            for other in positions[..<index] {
                #expect(!BoardLayout.overlaps(position, sizes[index], other, sizes[index], gap: 0))
            }
        }
    }

    @Test("Lote de 300 fotos com âncora: as mesmas vagas de um cartão por vez, com pelo menos 5 vezes menos testes de colisão")
    func batchResumesTheSearch() {
        // Fotos de pé e deitadas, como um soltar de verdade; o mural já tem 20 cartões em volta da âncora.
        let sizes = (0..<300).map { $0 % 3 == 0 ? (width: 180.0, height: 240.0) : (width: 240.0, height: 180.0) }
        let anchor = BoardPoint(x: 2_000, y: 1_500)
        let board = (0..<20).map { index in
            BoardItem(
                kind: .sticky, title: "\(index)",
                position: BoardPoint(x: 1_500 + Double(index % 5) * 200, y: 1_100 + Double(index / 5) * 180))
        }

        let batchChecks = BoardLayout.OverlapChecks()
        let batch = BoardLayout.$overlapChecks.withValue(batchChecks) {
            BoardLayout.importPositions(sizes: sizes, anchor: anchor, avoiding: board)
        }
        // A referência: um cartão por vez, cada busca do zero, com o anterior já no mural.
        let oneByOneChecks = BoardLayout.OverlapChecks()
        var placed: [(BoardPoint, (width: Double, height: Double))] = []
        let oneByOne = BoardLayout.$overlapChecks.withValue(oneByOneChecks) {
            sizes.map { size in
                let position = BoardLayout.importPositions(sizes: [size], anchor: anchor, avoiding: board, alsoAvoiding: placed)[0]
                placed.append((position, size))
                return position
            }
        }

        #expect(batch == oneByOne)
        #expect(batchChecks.count * 5 <= oneByOneChecks.count, "lote \(batchChecks.count) × um por vez \(oneByOneChecks.count)")
    }

    @Test("Contador de colisões permanece correto entre tarefas herdadas")
    func overlapChecksAreThreadSafe() async {
        let checks = BoardLayout.OverlapChecks()
        await BoardLayout.$overlapChecks.withValue(checks) {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<8 {
                    group.addTask {
                        for _ in 0..<1_000 {
                            _ = BoardLayout.overlaps(.zero, (1, 1), BoardPoint(x: 2, y: 2), (1, 1), gap: 0)
                        }
                    }
                }
            }
        }

        #expect(checks.count == 8_000)
    }

    @Test("Foto panorâmica sem tamanho gravado nunca fica com lado menor abaixo de 60 pt")
    func panoramaKeepsAMinimumSide() {
        func item(_ width: Int, _ height: Int) -> BoardItem {
            var item = BoardItem(kind: .image, title: "p", position: .zero)
            item.imageMetadata = ImageMetadata(pixelWidth: width, pixelHeight: height, fileSizeBytes: 1, colorProfile: nil, palette: [])
            return item
        }
        let minimum = BoardLayout.minimumImageSize.width
        for (width, height) in [(6000, 1000), (20_000, 1000), (1000, 20_000)] {
            let shown = BoardLayout.cardSize(for: item(width, height))
            #expect(min(shown.width, shown.height) >= minimum, "\(width):\(height) deu \(shown)")
            #expect(max(shown.width, shown.height) == 240)
            // Coerente: o tamanho padrão não é gravado como escolhido, e o mostrado é o mesmo.
            let standard = BoardSize(width: shown.width, height: shown.height)
            #expect(BoardLayout.normalizedSize(standard, for: .image, standard: shown) == nil)
            #expect(BoardLayout.size(of: item(width, height)) == shown)
        }
    }

    @Test(
        "Cartão com coordenada não finita ou enorme no mural não derruba a busca de vaga",
        arguments: [Double.nan, .infinity, 1e30, -1e30])
    func strangeCoordinatesDoNotCrash(value: Double) {
        let strange = BoardItem(kind: .sticky, title: "x", position: BoardPoint(x: value, y: value))
        let neighbor = BoardItem(kind: .sticky, title: "y", position: BoardPoint(x: 80, y: 80))

        // Sozinho ele é o "mais baixo" da grade; com um vizinho, a busca em anéis também passa por ele.
        let free = BoardLayout.freePosition(for: .sticky, avoiding: [strange])
        let crowded = BoardLayout.freePosition(for: .sticky, avoiding: [strange, neighbor])
        let near = BoardLayout.importPositions(kinds: [.sticky], anchor: BoardPoint(x: 140, y: 140), avoiding: [strange, neighbor])

        for point in [free, crowded] + near {
            #expect(point.x.isFinite && point.y.isFinite, "\(point)")
            #expect(abs(point.x) <= BoardLayout.maximumCoordinate && abs(point.y) <= BoardLayout.maximumCoordinate)
        }
    }

    @Test("Posição de fora presa ao mural: não finita vira 0, enorme para no limite, o resto fica igual")
    func outsidePositionsAreLimited() {
        let limit = BoardLayout.maximumCoordinate
        #expect(BoardLayout.withinLimits(BoardPoint(x: .nan, y: -.infinity)) == BoardPoint(x: 0, y: 0))
        #expect(BoardLayout.withinLimits(BoardPoint(x: 1e30, y: -1e30)) == BoardPoint(x: limit, y: -limit))
        #expect(BoardLayout.withinLimits(BoardPoint(x: -12.5, y: 340.125)) == BoardPoint(x: -12.5, y: 340.125))
    }

    // MARK: Área que a janela mostra

    /// Uma fileira de notas de 240 pt atravessando o meio da janela de 1 000 pt (de x 0 a 1 032, y 180 a 420), com a âncora no
    /// meio dela. Para o cartão de música (120 × 240) a vaga mais perto em cima (y −100, 280 pt acima do lugar centrado) e a de
    /// baixo (y 460) ficam à mesma distância, e o desempate prefere a de cima: debaixo da barra da janela.
    private let middleRow = (0..<4).map { index in
        BoardItem(kind: .text, title: "Nota \(index)", position: BoardPoint(x: Double(index) * 264, y: 180))
    }
    private let middleAnchor = BoardPoint(x: 500, y: 300)

    private func isInside(_ position: BoardPoint, _ size: (width: Double, height: Double), _ area: BoardRect) -> Bool {
        position.x >= area.minX && position.y >= area.minY && position.x + size.width <= area.maxX
            && position.y + size.height <= area.maxY
    }

    @Test("Com a área da janela e o meio tomado por notas de 240 pt, o cartão novo nasce inteiro na área, não debaixo da barra")
    func newCardPrefersTheVisibleArea() {
        let area = BoardRect(x: 0, y: 0, width: 1_000, height: 760)
        let music = BoardLayout.cardSize(for: .music)
        let outside = BoardLayout.importPositions(kinds: [.music], anchor: middleAnchor, avoiding: middleRow)[0]
        #expect(!isInside(outside, music, area), "pré-condição: sem a área, a vaga mais perto fica fora (\(outside))")

        let inside = BoardLayout.importPositions(kinds: [.music], anchor: middleAnchor, avoiding: middleRow, within: area)[0]
        #expect(isInside(inside, music, area), "vaga em \(inside), área \(area)")
        #expect(inside == BoardPoint(x: 440, y: 460))
        for note in middleRow {
            #expect(!BoardLayout.overlaps(inside, music, note.position, BoardLayout.cardSize(for: .text), gap: 24))
        }

        let text = BoardLayout.freeTextPosition(avoiding: middleRow, freeTexts: [], anchor: middleAnchor, within: area)
        #expect(isInside(text, BoardLayout.freeTextSize, area), "texto livre em \(text), área \(area)")
    }

    @Test("Sem vaga inteira dentro da área, vale a mais perto de fora, a mesma de sem área")
    func withoutRoomInsideFallsBackToTheNearest() {
        // 600 pt de altura: nem em cima nem embaixo da fileira cabe um cartão de 240 pt.
        let area = BoardRect(x: 0, y: 0, width: 1_000, height: 600)
        let nearest = BoardLayout.importPositions(kinds: [.music], anchor: middleAnchor, avoiding: middleRow)
        #expect(BoardLayout.importPositions(kinds: [.music], anchor: middleAnchor, avoiding: middleRow, within: area) == nearest)
        #expect(
            BoardLayout.freeTextPosition(avoiding: middleRow, freeTexts: [], anchor: middleAnchor, within: area)
                == BoardLayout.freeTextPosition(avoiding: middleRow, freeTexts: [], anchor: middleAnchor))
    }

    @Test("Lote com a área: enche a área primeiro, depois a vaga mais perto de fora, igual a um cartão por vez")
    func batchFillsTheVisibleAreaFirst() {
        let area = BoardRect(x: 0, y: 0, width: 1_000, height: 760)
        let sizes = Array(repeating: BoardLayout.cardSize(for: .sticky), count: 40)
        let batch = BoardLayout.importPositions(sizes: sizes, anchor: middleAnchor, avoiding: middleRow, within: area)
        var placed: [(BoardPoint, (width: Double, height: Double))] = []
        let oneByOne = sizes.map { size in
            let position = BoardLayout.importPositions(
                sizes: [size], anchor: middleAnchor, avoiding: middleRow, alsoAvoiding: placed, within: area)[0]
            placed.append((position, size))
            return position
        }
        #expect(batch == oneByOne)
        // Os que couberam na área vêm antes de qualquer um de fora.
        let inside = batch.map { isInside($0, sizes[0], area) }
        #expect(inside.first == true && inside.contains(false), "pré-condição: o lote passa da área")
        #expect(inside.drop { $0 }.allSatisfy { !$0 }, "um cartão de fora antes de a área encher")
    }
}
