import CoreGraphics
import ImageIO
import MuralKit
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Mural

/// A imagem do mural inteiro: o tamanho vem da caixa do conteúdo mais a margem, e os pixels mostram o que foi desenhado.
@Suite("Exportar o mural como imagem")
@MainActor
struct BoardImageExporterTests {
    private func makeModel(_ board: Board, in directory: URL) -> BoardModel {
        BoardModel(
            board: board, store: BoardStore(directory: directory.appendingPathComponent("Pacote", isDirectory: true)),
            persistence: .deferred)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func sticky(at x: Double, _ y: Double) -> BoardItem {
        BoardItem(kind: .sticky, title: "Oi", position: BoardPoint(x: x, y: y), text: "Oi", stickyColor: .yellow)
    }

    /// Lado, em pixels, da imagem de um post-it sozinho: (lado do post-it + 2 × margem) × escala. A conta parte do tamanho
    /// padrão do tipo, para a expectativa acompanhar a régua dos cartões quando ela mudar.
    private static var singleStickySide: Int {
        let sticky = BoardLayout.cardSize(for: .sticky)
        #expect(sticky.width == sticky.height, "o post-it padrão é quadrado")
        return Int((CGFloat(sticky.width) + 2 * BoardImageExporter.margin) * BoardImageExporter.preferredScale)
    }

    /// RGBA do pixel (x, y), em sRGB, de 0 a 255.
    private static func pixel(of image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // O contexto conta de baixo para cima: a imagem é deslocada para o pixel pedido cair em (0, 0).
            context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            return true
        }
        #expect(drawn)
        return bytes
    }

    @Test("Um post-it vira a imagem de 2x da caixa dele mais a margem, com a cor dele no centro e o fundo nos cantos")
    func smallBoardHasExpectedSizeAndPixels() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = makeModel(Board(items: [Self.sticky(at: 400, 300)]), in: directory)

        let image = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))

        let side = Self.singleStickySide
        #expect(image.width == side && image.height == side, "\(image.width) × \(image.height)")
        let center = try Self.pixel(of: image, x: side / 2, y: side / 2)
        #expect(abs(Int(center[0]) - 255) < 6 && abs(Int(center[1]) - 237) < 8 && abs(Int(center[2]) - 158) < 10, "centro: \(center)")
        let corner = try Self.pixel(of: image, x: 4, y: 4)
        #expect(corner != center && corner[3] == 255, "canto: \(corner)")
    }

    @Test("Mural vazio vira uma imagem mínima, só com o fundo, sem travar")
    func emptyBoardGivesMinimumImage() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = makeModel(Board(), in: directory)

        let image = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))

        #expect(image.width == 640 && image.height == 400, "\(image.width) × \(image.height)")
    }

    @Test("Exportar como Imagem… desenha e abre o painel de salvar com o PNG pronto")
    func beginPresentsTheSavePanel() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = makeModel(Board(items: [Self.sticky(at: 400, 300)]), in: directory)
        let controller = FileExportController()

        let failure = await controller.begin(
            board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light, name: "Mural de teste")

        #expect(failure == nil)
        #expect(controller.isExporterPresented, "o painel de salvar tem de abrir depois do desenho")
        #expect(controller.contentType == .png)
        #expect(controller.document?.suggestedName == "Mural de teste")
        controller.finish()
        #expect(controller.document == nil && !controller.isExporterPresented)
    }

    @Test("Mural muito largo reduz a escala para o maior lado não passar de 8192 pixels")
    func hugeBoardIsCapped() {
        let board = Board(items: [Self.sticky(at: 0, 0), Self.sticky(at: 9_000, 0)])
        let layout = BoardCoverLayout.make(for: board, coverWidth: 1, coverHeight: 1, maximumItems: Int.max)

        let geometry = BoardImageExporter.geometry(for: layout)

        // Do começo do primeiro ao fim do segundo (9.000 + lado do post-it), mais a margem dos dois lados.
        #expect(geometry.size.width == 9_000 + CGFloat(BoardLayout.cardSize(for: .sticky).width) + 2 * BoardImageExporter.margin)
        #expect(geometry.scale < 2)
        #expect(geometry.size.width * geometry.scale <= 8_192.001)
    }

    @Test("Mural só com diagrama tem tamanho finito e maior que zero; no misto o diagrama entra na medida")
    func diagramsEnterTheGeometry() {
        let diagram = BoardDiagram(
            position: BoardPoint(x: 500, y: 0),
            diagram: Diagram(nodes: [.init(id: "A", label: "A", width: 300, height: 100)]))
        let only = BoardImageExporter.geometry(
            for: BoardCoverLayout.make(for: Board(diagrams: [diagram]), coverWidth: 1, coverHeight: 1, maximumItems: Int.max))
        #expect(only.size.width.isFinite && only.size.height.isFinite)
        #expect(only.size.width == 300 + 160 && only.size.height == 100 + 160)

        let mixed = BoardImageExporter.geometry(
            for: BoardCoverLayout.make(
                for: Board(items: [Self.sticky(at: 0, 0)], diagrams: [diagram]), coverWidth: 1, coverHeight: 1, maximumItems: Int.max))
        // Do cartão em 0 ao fim do diagrama em 500 + 300, mais as margens.
        let expectedWidth: CGFloat = 960
        #expect(mixed.size.width >= expectedWidth - 0.5 && mixed.size.width <= expectedWidth + 0.5, "\(mixed.size.width)")
    }

    @Test("O PNG gravado tem as dimensões da imagem e o nome pedido")
    func writesPNGWithTheRequestedName() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = makeModel(Board(items: [Self.sticky(at: 0, 0)]), in: directory)

        let url = try await BoardImageExporter.writePNG(
            board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .dark, name: "Meu Mural"
        ).url
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(url.lastPathComponent == "Meu Mural.png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == Self.singleStickySide)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == Self.singleStickySide)
    }

    // MARK: Texto livre, foto, aparência escura e limite

    private static func luminance(_ pixel: [UInt8]) -> Int { (Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 3 }

    @Test("O texto livre cabe dentro da imagem, com a margem de cada lado")
    func freeTextFitsInsideTheImage() throws {
        let board = Board(freeTexts: [BoardFreeText(text: "Oi", position: BoardPoint(x: 100, y: 100))])
        let layout = BoardCoverLayout.make(for: board, coverWidth: 1, coverHeight: 1, maximumItems: Int.max)

        let geometry = BoardImageExporter.geometry(for: layout)

        let box = try #require(layout.freeTextSizes.first)
        // A imagem é a caixa do texto mais a margem dos dois lados (a caixa cabe inteira).
        #expect(geometry.size.width >= CGFloat(box.width) + 2 * BoardImageExporter.margin)
        #expect(geometry.size.height >= CGFloat(box.height) + 2 * BoardImageExporter.margin)
        #expect(geometry.size.width < CGFloat(box.width) + 2 * BoardImageExporter.margin + 1)
    }

    @Test("Aparência escura: o fundo e o papel do texto livre são escuros, e as letras são claras")
    func darkAppearanceDrawsDarkBackgroundAndLightText() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = Board(freeTexts: [BoardFreeText(text: "MMMM MMMM", position: BoardPoint(x: 0, y: 0))])
        let model = makeModel(board, in: directory)

        let image = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .dark))

        let corner = try Self.pixel(of: image, x: 4, y: 4)
        #expect(Self.luminance(corner) < 110, "fundo: \(corner)")
        // Dentro da caixa do texto, perto da borda (sem letras), o papel também é escuro.
        let paper = try Self.pixel(of: image, x: 2 * 80 + 8, y: 2 * 80 + 8)
        #expect(Self.luminance(paper) < 110, "papel: \(paper)")
        var brightest = 0
        for y in stride(from: 160, to: image.height - 160, by: 2) {
            for x in stride(from: 160, to: image.width - 160, by: 2) {
                brightest = max(brightest, Self.luminance(try Self.pixel(of: image, x: x, y: y)))
            }
        }
        #expect(brightest > 200, "letras claras: \(brightest)")
    }

    @Test("A foto aparece nos pixels da imagem")
    func photoAppearsInThePixels() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory.appendingPathComponent("Pacote", isDirectory: true))
        try FileManager.default.createDirectory(at: store.itemsDirectory, withIntermediateDirectories: true)
        try Self.solidPNG(width: 300, height: 300, red: 255, green: 0, blue: 0)
            .write(to: store.itemsDirectory.appendingPathComponent("foto.png"))
        let photo = BoardItem(kind: .image, title: "Foto", position: BoardPoint(x: 0, y: 0), fileName: "foto.png")
        let model = BoardModel(board: Board(items: [photo]), store: store, persistence: .deferred)

        let image = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))

        let center = try Self.pixel(of: image, x: image.width / 2, y: image.height / 2)
        #expect(center[0] > 200 && center[1] < 80 && center[2] < 80, "centro: \(center)")
    }

    @Test(
        "A capa do Apple Music não sai na imagem exportada; o cartão fica com a cor dela",
        arguments: [ColorScheme.light, .dark])
    func musicArtworkIsLeftOut(colorScheme: ColorScheme) async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let previews = directory.appendingPathComponent("Prévias", isDirectory: true)
        try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
        try Self.solidPNG(width: 300, height: 300, red: 255, green: 0, blue: 0)
            .write(to: previews.appendingPathComponent("capa.png"))
        let album = BoardItem(
            kind: .music, title: "Álbum", position: BoardPoint(x: 0, y: 0),
            music: MusicSnapshot(
                kind: .album, catalogID: "1", title: "Álbum", artworkFile: "capa.png", backgroundHex: "#0000ff",
                primaryTextHex: "#ffffff"))
        let model = makeModel(Board(items: [album]), in: directory)

        let image = try #require(
            await BoardImageExporter.render(
                board: model.board, model: model, linkPreviewFiles: LinkPreviewFiles(directory: previews),
                colorScheme: colorScheme))

        let (red, blue) = try Self.countRedAndBlue(in: image)
        #expect(red == 0, "pixels vermelhos (a capa em disco): \(red)")
        #expect(blue == 0, "pixels azuis (cor legada #0000ff): \(blue)")
    }

    @Test("A capa do Apple Music dentro de uma pasta também não sai na imagem exportada")
    func musicArtworkInsideFolderIsLeftOut() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let previews = directory.appendingPathComponent("Prévias", isDirectory: true)
        try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
        try Self.solidPNG(width: 300, height: 300, red: 255, green: 0, blue: 0)
            .write(to: previews.appendingPathComponent("capa.png"))
        let folder = BoardItem(kind: .folder, title: "Pasta", position: BoardPoint(x: 0, y: 0), colorTag: .green)
        let album = BoardItem(
            kind: .music, title: "Álbum", parentID: folder.id,
            music: MusicSnapshot(
                kind: .album, catalogID: "1", title: "Álbum", artworkFile: "capa.png", backgroundHex: "#0000ff",
                primaryTextHex: "#ffffff"))
        let model = makeModel(Board(items: [folder, album]), in: directory)

        let image = try #require(
            await BoardImageExporter.render(
                board: model.board, model: model, linkPreviewFiles: LinkPreviewFiles(directory: previews),
                colorScheme: .light))

        let (red, _) = try Self.countRedAndBlue(in: image)
        #expect(red == 0, "pixels vermelhos (a capa): \(red)")
        // A etiqueta verde é da própria pasta: sem ela desenhada, "sem vermelho" passaria com a pasta ausente.
        var green = 0
        for y in stride(from: 0, to: image.height, by: 2) {
            for x in stride(from: 0, to: image.width, by: 2) {
                let p = try Self.pixel(of: image, x: x, y: y)
                if p[1] > 150 && p[0] < 100 && p[2] < 120 { green += 1 }
            }
        }
        #expect(green > 0, "pixels verdes (a etiqueta da pasta): \(green)")
    }

    @Test(
        "Prévias raspadas de sites de terceiros (og:image e favicon) não saem na imagem PNG exportada, nem no leque da pasta",
        arguments: [false, true])
    func webLinkPreviewImagesAreLeftOut(insideFolder: Bool) async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let previews = directory.appendingPathComponent("Prévias", isDirectory: true)
        try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
        try Self.solidPNG(width: 300, height: 300, red: 255, green: 0, blue: 0)
            .write(to: previews.appendingPathComponent("og.png"))
        try Self.solidPNG(width: 32, height: 32, red: 255, green: 0, blue: 0)
            .write(to: previews.appendingPathComponent("favicon.png"))
        let folder = BoardItem(kind: .folder, title: "Pasta", position: BoardPoint(x: 0, y: 0))
        let link = BoardItem(
            kind: .link, title: "Artigo", parentID: insideFolder ? folder.id : nil, position: BoardPoint(x: 0, y: 0),
            link: LinkInfo(
                url: try #require(URL(string: "https://example.test/artigo")),
                summary: "Resumo externo",
                previewImageFile: "og.png",
                iconFile: "favicon.png",
                preview: .ready(fetchedAt: .now)))
        let model = makeModel(Board(items: insideFolder ? [folder, link] : [link]), in: directory)

        let image = try #require(
            await BoardImageExporter.render(
                board: model.board, model: model, linkPreviewFiles: LinkPreviewFiles(directory: previews),
                colorScheme: .light))

        let (red, _) = try Self.countRedAndBlue(in: image)
        #expect(red == 0, "pixels vermelhos da og:image/favicon de terceiro não podem sair no PNG: \(red)")
    }

    private static func countRedAndBlue(in image: CGImage) throws -> (red: Int, blue: Int) {
        var red = 0
        var blue = 0
        for y in stride(from: 0, to: image.height, by: 2) {
            for x in stride(from: 0, to: image.width, by: 2) {
                let p = try pixel(of: image, x: x, y: y)
                if p[0] > 200 && p[1] < 80 && p[2] < 80 { red += 1 }
                if p[2] > 200 && p[0] < 80 && p[1] < 80 { blue += 1 }
            }
        }
        return (red, blue)
    }

    @Test("Passar de 150 miniaturas avisa; 150 ou menos não")
    func thumbnailBudgetWarns() {
        #expect(!BoardImageExporter.exceedsThumbnailBudget(requestCount: BoardImageExporter.maximumThumbnails))
        #expect(BoardImageExporter.exceedsThumbnailBudget(requestCount: BoardImageExporter.maximumThumbnails + 1))
    }

    @Test("Um mural com mais fotos que o limite sai marcado como incompleto")
    func bigBoardIsReportedIncomplete() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let items = (0...BoardImageExporter.maximumThumbnails).map { index in
            BoardItem(
                kind: .image, title: "F\(index)", position: BoardPoint(x: Double(index % 20) * 200, y: Double(index / 20) * 200),
                fileName: "f\(index).png")
        }
        let model = makeModel(Board(items: items), in: directory)

        let rendering = try #require(
            await BoardImageExporter.renderReporting(
                board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))

        #expect(rendering.isThumbnailsIncomplete)
    }

    // MARK: Tinta

    @Test("A imagem inclui a tinta: a caixa cresce até o traço e o pixel do traço tem a cor dele")
    func exportIncludesInk() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blue = InkColor(red: 0x00, green: 0x7A, blue: 0xFF)
        // Post-it de 110 × 110 em (0, 0) e um traço de marcador que vai além dele, para a direita.
        let line = InkStroke(
            points: [BoardPoint(x: 200, y: 50), BoardPoint(x: 400, y: 50)], width: 10, color: blue, tool: .marker
        ).normalized()
        let model = makeModel(Board(items: [Self.sticky(at: 0, 0)], ink: [line]), in: directory)

        let layout = BoardCoverLayout.make(for: model.board, coverWidth: 1, coverHeight: 1, maximumItems: Int.max)
        let geometry = BoardImageExporter.geometry(for: layout)
        // Do canto do post-it (0) até a ponta redonda do traço (405), mais a margem dos dois lados.
        #expect(geometry.size.width == 405 + 2 * BoardImageExporter.margin, "\(geometry.size)")

        let image = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))
        let onStroke = try Self.pixel(of: image, x: (300 + 80) * 2, y: (50 + 80) * 2)
        #expect(
            Int(onStroke[0]) < 30 && abs(Int(onStroke[1]) - 0x7A) < 14 && Int(onStroke[2]) > 230, "no traço: \(onStroke)")
        let below = try Self.pixel(of: image, x: (300 + 80) * 2, y: (50 + 80 + 20) * 2)
        #expect(Int(below[0]) > 150, "abaixo do traço fica o fundo claro, sem o azul: \(below)")
    }

    @Test("Na aparência escura, a tinta preta sai clara, como o texto; na clara, sai preta. O arquivo continua com o preto")
    func blackInkFollowsTheAppearance() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let line = InkStroke(
            points: [BoardPoint(x: 0, y: 50), BoardPoint(x: 300, y: 50)], width: 10, color: .black, tool: .marker
        ).normalized()
        let model = makeModel(Board(ink: [line]), in: directory)

        let dark = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .dark))
        let light = try #require(
            await BoardImageExporter.render(board: model.board, model: model, linkPreviewFiles: nil, colorScheme: .light))

        // A caixa do traço começa em (-5, 45): o meio da linha, (150, 50), cai em (155 + 80, 5 + 80) pontos.
        let onDark = try Self.pixel(of: dark, x: (155 + 80) * 2, y: (5 + 80) * 2)
        #expect(Self.luminance(onDark) > 220, "no escuro, o traço preto sai claro: \(onDark)")
        let darkBackground = try Self.pixel(of: dark, x: 4, y: 4)
        #expect(Self.luminance(darkBackground) < 110, "e o fundo continua escuro: \(darkBackground)")
        let onLight = try Self.pixel(of: light, x: (155 + 80) * 2, y: (5 + 80) * 2)
        #expect(Self.luminance(onLight) < 30, "no claro, sai preto: \(onLight)")
        #expect(model.board.ink.first?.color == .black, "o mural guarda o preto")
    }

    @Test("Um mural só com lápis e marcador cria só a camada deles; o marca-texto ganha a sua só quando existe")
    func pictureCreatesOnlyTheLayersInUse() {
        func stroke(_ tool: InkTool) -> InkStroke {
            InkStroke(points: [BoardPoint(x: 0, y: 0), BoardPoint(x: 10, y: 0)], width: 2, color: .black, tool: tool)
        }
        #expect(InkPictureLayer.layers(for: [stroke(.pen), stroke(.marker)]) == (highlighters: false, opaque: true))
        #expect(InkPictureLayer.layers(for: [stroke(.highlighter)]) == (highlighters: true, opaque: false))
        #expect(InkPictureLayer.layers(for: [stroke(.pen), stroke(.highlighter)]) == (highlighters: true, opaque: true))
    }

    @Test("Mural só com tinta exporta a caixa dos traços, não a imagem mínima de mural vazio")
    func inkOnlyBoardIsNotEmptyImage() throws {
        let line = InkStroke(
            points: [BoardPoint(x: 0, y: 0), BoardPoint(x: 600, y: 300)], width: 4, color: .black, tool: .pen
        ).normalized()
        let layout = BoardCoverLayout.make(
            for: Board(ink: [line]), coverWidth: 1, coverHeight: 1, maximumItems: Int.max)

        let geometry = BoardImageExporter.geometry(for: layout)

        #expect(geometry.size.width == 604 + 2 * BoardImageExporter.margin, "\(geometry.size)")
        #expect(geometry.size.height == 304 + 2 * BoardImageExporter.margin, "\(geometry.size)")
    }

    private static func solidPNG(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(
            red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
