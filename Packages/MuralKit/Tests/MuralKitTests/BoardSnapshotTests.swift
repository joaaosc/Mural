import AppKit
import PDFKit
import Testing

@testable import MuralKit

@Suite("Desenho do mural para o Finder")
struct BoardSnapshotTests {
    private func package(_ board: Board, files: [String: Data] = [:]) throws -> URL {
        let package = FileManager.default.temporaryDirectory.appending(path: "MuralSnapshot-\(UUID().uuidString).buvard")
        try FileManager.default.createDirectory(at: package.appending(path: "Items"), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        try encoder.encode(BoardManifest(id: BoardID(), name: "Fora")).write(to: package.appending(path: "manifest.json"))
        try encoder.encode(board).write(to: package.appending(path: "board.json"))
        for (name, data) in files { try data.write(to: package.appending(components: "Items", name)) }
        return package
    }

    /// Uma foto com a metade de cima vermelha e a de baixo azul: de ponta-cabeça, o teste vê.
    private func photo() throws -> Data {
        let context = try bitmap(CGSize(width: 40, height: 40)) { context in
            context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 20, width: 40, height: 20))
        }
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    private func bitmap(_ size: CGSize, draw: (CGContext) -> Void) throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(context)
        return context
    }

    /// Vermelho, verde e azul, de 0 a 1, no ponto dado contando do canto de cima.
    private func color(of image: CGContext, _ x: Double, _ y: Double) throws -> [Double] {
        let pixel = try #require(image.data) + Int(y) * image.bytesPerRow + Int(x) * 4
        return (0..<3).map { (Double(pixel.load(fromByteOffset: $0, as: UInt8.self)) / 25.5).rounded() / 10 }
    }

    /// A prévia: um PDF, como o do Quick Look.
    private func preview(of snapshot: BoardSnapshot) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: snapshot.size)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        snapshot.draw(in: context)
        context.endPDFPage()
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    @Test("Foto, post-it e tinta saem no lugar, na cor e de pé, numa página com a proporção do conteúdo")
    func drawsTheBoard() async throws {
        let board = Board(
            items: [
                BoardItem(kind: .image, title: "Foto", position: .zero, fileName: "foto.png", size: BoardSize(width: 240, height: 240)),
                BoardItem(kind: .sticky, title: "", position: BoardPoint(x: 360, y: 0), stickyColor: .green),
            ],
            ink: [InkStroke(points: [BoardPoint(x: 360, y: 200), BoardPoint(x: 480, y: 200)], width: 20, color: .black, tool: .marker)])
        let package = try package(board, files: ["foto.png": photo()])
        defer { try? FileManager.default.removeItem(at: package) }

        let snapshot = try await BoardSnapshot(package: package, fitting: CGSize(width: 512, height: 512), scale: 1)
        // O conteúdo tem 480 × 240 pontos (2 por 1), mais a margem igual dos quatro lados.
        #expect(snapshot.size.width == 512 && (256...290).contains(snapshot.size.height))

        let image = try bitmap(snapshot.size, draw: snapshot.draw)
        let margin = 512 * 0.04
        let scale = (512 - 2 * margin) / 480
        let top = (snapshot.size.height - 240 * scale) / 2
        func at(_ x: Double, _ y: Double) throws -> [Double] { try color(of: image, margin + x * scale, top + y * scale) }
        #expect(try at(120, 60) == [1, 0, 0], "a metade de cima da foto")
        #expect(try at(120, 180) == [0, 0, 1], "a metade de baixo da foto")
        #expect(try at(420, 60) == [0.8, 0.9, 0.8], "o post-it verde")
        #expect(try at(420, 200) == [0, 0, 0], "o traço")
        #expect(try color(of: image, 3, 3) == [0.9, 0.9, 0.9], "o fundo")
    }

    @Test("A prévia traz os textos dos cartões, sem repetir a primeira linha da nota e sem o nome que veio do Mapas")
    func writesTheTexts() async throws {
        let url = try #require(URL(string: "https://maps.apple.com/?q=Torre"))
        let board = Board(
            items: [
                BoardItem(kind: .text, title: "Roteiro", text: "Roteiro\n\n## Manhã\n- **Pastel** de nata"),
                BoardItem(
                    kind: .checklist, title: "Mala", position: BoardPoint(x: 300, y: 0), caption: "Até sexta",
                    checklist: ChecklistDocument(
                        title: "Mala", sections: [ChecklistSection(title: "", entries: [ChecklistEntry(text: "Guarda-chuva")])])),
                BoardItem(
                    kind: .table, title: "Gastos", position: BoardPoint(x: 600, y: 0),
                    table: TableSnapshot(columns: [.init(name: "Bonde", kind: .text)], rows: [[.text("Elétrico")]])),
                BoardItem(
                    kind: .appLink, title: "Torre de Belém", position: BoardPoint(x: 900, y: 0),
                    appLink: AppLinkSnapshot(app: .maps, url: url, title: "Torre de Belém")),
            ], freeTexts: [BoardFreeText(text: "Lisboa", position: BoardPoint(x: 0, y: 300))])
        let package = try package(board)
        defer { try? FileManager.default.removeItem(at: package) }

        let snapshot = try await BoardSnapshot(package: package, fitting: CGSize(width: 1_600, height: 1_200), scale: 2)
        let text = try #require(preview(of: snapshot).string)
        for expected in ["Manhã", "Pastel de nata", "Guarda-chuva", "Até sexta", "Bonde", "Elétrico", "Lisboa"] {
            #expect(text.contains(expected), "\(expected)")
        }
        #expect(text.components(separatedBy: "Roteiro").count == 2, "o título aparece uma vez")
        #expect(!text.contains("Torre de Belém"))
    }

    /// O sistema já gravou no PDF um quadrado cheio no lugar de cada símbolo, com a miniatura certa.
    @Test("A prévia sai igual à miniatura, com os símbolos inteiros")
    func previewMatchesTheThumbnail() async throws {
        let board = Board(items: [
            BoardItem(kind: .folder, title: ""),
            BoardItem(
                kind: .checklist, title: "", position: BoardPoint(x: 300, y: 0),
                checklist: ChecklistDocument(
                    title: "",
                    sections: [
                        ChecklistSection(title: "", entries: [ChecklistEntry(text: "", isDone: true), ChecklistEntry(text: "")])
                    ])),
        ])
        let package = try package(board)
        defer { try? FileManager.default.removeItem(at: package) }

        let snapshot = try await BoardSnapshot(package: package, fitting: CGSize(width: 1_024, height: 1_024), scale: 1)
        let page = try #require(preview(of: snapshot).page(at: 0)?.pageRef)
        let thumbnail = try bitmap(snapshot.size, draw: snapshot.draw)
        let preview = try bitmap(snapshot.size) { $0.drawPDFPage(page) }
        var different = 0
        for y in 0..<Int(snapshot.size.height) {
            for x in 0..<Int(snapshot.size.width) {
                let (a, b) = try (color(of: thumbnail, Double(x), Double(y)), color(of: preview, Double(x), Double(y)))
                if zip(a, b).contains(where: { abs($0 - $1) > 0.35 }) { different += 1 }
            }
        }
        // Só a suavização das bordas pode variar: os quadrados passavam de 700 pontos.
        #expect(different < 150, "\(different) pontos diferentes")
    }

    @Test("O texto livre antigo, gravado numa caixa menor que ele, aparece até o fim dentro da página", arguments: [20, 28])
    func freeTextGrowsInsideThePage(lines: Int) async throws {
        let text = BoardFreeText(
            text: String(repeating: "Linha 1\n", count: lines) + "Fim", position: .zero, size: BoardSize(width: 240, height: 120))
        let package = try package(Board(freeTexts: [text]))
        defer { try? FileManager.default.removeItem(at: package) }
        let snapshot = try await BoardSnapshot(package: package, fitting: CGSize(width: 800, height: 600), scale: 2)
        let page = try #require(try preview(of: snapshot).page(at: 0))
        #expect(page.selection(for: CGRect(origin: .zero, size: snapshot.size))?.string?.contains("Fim") == true)
    }

    @Test("Imagens empilhadas dividem um teto de memória, e um mural comum continua com todos os pixels")
    func stackedImagesShareTheMemoryBudget() {
        func sides(_ items: [BoardItem]) -> (drawn: [Int], wanted: Int) {
            let layout = BoardCoverLayout.make(
                for: Board(items: items), coverWidth: 1_600, coverHeight: 1_200, padding: 48, maximumScale: 1.5)
            let requests = BoardSnapshot.imageRequests(for: layout, in: URL(filePath: "/tmp"), previewNames: [], scale: 2)
            return (requests.map(\.side), Int((layout.itemSizes[0].height * layout.scale * 2).rounded(.up)))
        }
        let size = BoardSize(width: 480, height: 640)
        let stacked = (0..<12).map { BoardItem(kind: .pdf, title: "\($0)", position: .zero, fileName: "\($0).pdf", size: size) }
        let reduced = sides(stacked).drawn
        #expect(reduced.count == 12)
        #expect(reduced.reduce(0) { $0 + 4 * $1 * $1 } <= BoardSnapshot.maximumImageBytes)
        #expect(reduced.allSatisfy { $0 > 1_000 })
        // Lado a lado, cada foto sai com os pixels do lugar que ocupa.
        let grid = (0..<12).map {
            BoardItem(
                kind: .image, title: "\($0)", position: BoardPoint(x: Double($0 % 4) * 260, y: Double($0 / 4) * 260), fileName: "\($0).png",
                size: BoardSize(width: 240, height: 240))
        }
        #expect(sides(grid).drawn == Array(repeating: sides(grid).wanted, count: 12))
    }

    @Test("O que o app recusa abrir também não é desenhado")
    func refusesWhatTheAppRefuses() async throws {
        var newer = Board()
        newer.formatVersion = Board.currentFormatVersion + 1
        let future = try package(newer)
        // Um atalho no lugar da foto levaria a miniatura a um arquivo de fora do mural.
        let link = try package(Board(items: [BoardItem(kind: .image, title: "Foto", fileName: "foto.png")]))
        let outside = FileManager.default.temporaryDirectory.appending(path: "MuralSnapshot-\(UUID().uuidString).png")
        try photo().write(to: outside)
        try FileManager.default.createSymbolicLink(at: link.appending(components: "Items", "foto.png"), withDestinationURL: outside)
        defer { for url in [future, link, outside] { try? FileManager.default.removeItem(at: url) } }

        for package in [future, link] {
            await #expect(throws: BoardPortablePackageError.self) {
                try await BoardSnapshot(package: package, fitting: CGSize(width: 256, height: 256), scale: 1)
            }
        }
    }

    @Test("Mural vazio, cartão perdido longe e mídia ilegível não derrubam o desenho")
    func survivesOddBoards() async throws {
        let far = BoardItem(kind: .sticky, title: "Longe", position: BoardPoint(x: 1e300, y: -1e300))
        let broken = BoardItem(kind: .image, title: "Ilegível", fileName: "foto.png")
        for (board, files) in [(Board(), [:]), (Board(items: [far, broken]), ["foto.png": Data("não é imagem".utf8)])] {
            let package = try package(board, files: files)
            defer { try? FileManager.default.removeItem(at: package) }
            let snapshot = try await BoardSnapshot(package: package, fitting: CGSize(width: 64, height: 64), scale: 2)
            #expect(max(snapshot.size.width, snapshot.size.height) == 64 && min(snapshot.size.width, snapshot.size.height) >= 32)
            _ = try bitmap(snapshot.size, draw: snapshot.draw)
        }
    }
}
