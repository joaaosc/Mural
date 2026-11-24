import Foundation
import MuralKit
import PDFKit
import Testing

@testable import MuralSearch

/// Gerador com semente fixa (SplitMix64): a mesma semente dá sempre a mesma sequência, e uma falha se repete.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// PDF e EPUB estragados no extrator de texto da busca: a extração nunca lança (a não ser o cancelamento), nunca cai e devolve só
/// pedaços com texto de verdade. Documento que não abre não tem texto, e isso não é erro: o cartão continua achável pelo resto.
@Suite("Texto de PDF e EPUB corrompidos para a busca", .timeLimit(.minutes(3)))
struct CorruptedDocumentTextTests {
    private func write(_ data: Data, named name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func expectSane(_ text: DocumentText, _ label: String) {
        #expect(text.segments.allSatisfy { $0.index >= 0 && !$0.text.isEmpty }, "\(label): pedaço vazio ou com índice negativo")
        #expect(text.segments.map(\.index) == text.segments.map(\.index).sorted(), "\(label): pedaços fora de ordem")
    }

    private func extractNeverThrows(_ url: URL, kind: DocumentText.Kind, _ label: String) -> DocumentText? {
        do {
            let text = try DocumentTextExtractor.extract(from: url, kind: kind)
            expectSane(text, label)
            return text
        } catch {
            Issue.record("\(label): a extração lançou \(error)")
            return nil
        }
    }

    @Test("arquivo de 0 byte, lixo e pasta no lugar do documento não dão texto nem erro", arguments: [DocumentText.Kind.pdf, .epub])
    func notADocument(_ kind: DocumentText.Kind) throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        var generator = SeededGenerator(state: 11)
        let inputs: [(String, Data)] = [
            ("vazio", Data()), ("um byte", Data([0x25])), ("zeros", Data(count: 65_536)), ("texto", Data("isto não é um documento".utf8)),
            ("lixo", Data((0..<32_768).map { _ in UInt8.random(in: 0...255, using: &generator) })),
            ("só a assinatura de PDF", Data("%PDF-1.7\n".utf8)), ("só a assinatura de zip", Data([0x50, 0x4B, 0x03, 0x04])),
        ]
        for (name, data) in inputs {
            let url = try write(data, named: "\(name).bin", in: folder)
            let text = extractNeverThrows(url, kind: kind, "\(kind) \(name)")
            #expect(text?.segments.isEmpty == true, "\(kind) \(name): o lixo deu texto")
        }
        let directory = folder.appendingPathComponent("pasta", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #expect(extractNeverThrows(directory, kind: kind, "\(kind) pasta")?.segments.isEmpty == true)
    }

    @Test("o PDF cortado em qualquer ponto nunca derruba a extração")
    func truncatedPDF() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("bom.pdf")
        DocumentFixtures.writePDF(["Primeira página com texto", "Segunda página com texto", "Terceira"], to: good)
        let data = try Data(contentsOf: good)
        #expect(extractNeverThrows(good, kind: .pdf, "PDF inteiro")?.segments.count == 3)
        for length in Set((0..<40).map { data.count * $0 / 40 }.sorted() + [data.count - 1, data.count - 20]) {
            let url = try write(data.prefix(length), named: "cortado-\(length).pdf", in: folder)
            _ = extractNeverThrows(url, kind: .pdf, "PDF cortado em \(length) de \(data.count)")
        }
    }

    @Test("o PDF com um byte trocado nunca derruba a extração")
    func flippedPDF() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("bom.pdf")
        DocumentFixtures.writePDF(["Primeira página com texto", "Segunda página com texto"], to: good)
        let data = try Data(contentsOf: good)
        var generator = SeededGenerator(state: 21)
        for round in 0..<60 {
            var damaged = data
            damaged[Int.random(in: 0..<damaged.count, using: &generator)] ^= UInt8.random(in: 1...255, using: &generator)
            let url = try write(damaged, named: "trocado-\(round).pdf", in: folder)
            _ = extractNeverThrows(url, kind: .pdf, "PDF com byte trocado (rodada \(round))")
        }
    }

    @Test("o EPUB cortado em qualquer ponto não dá texto, e com um byte trocado nunca derruba a extração")
    func damagedEPUB() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("bom.epub")
        try DocumentFixtures.writeEPUB(
            chapters: [("Um", "Texto do primeiro capítulo."), ("Dois", "Texto do segundo capítulo.")], to: good)
        let data = try Data(contentsOf: good)
        #expect(extractNeverThrows(good, kind: .epub, "EPUB inteiro")?.segments.count == 2)
        // O zip sem o fim do diretório não abre: nenhum texto, por maior que seja o pedaço que sobrou.
        for length in Set((0..<80).map { data.count * $0 / 80 }.sorted() + [data.count - 1, data.count - 21]) {
            let url = try write(data.prefix(length), named: "cortado-\(length).epub", in: folder)
            let text = extractNeverThrows(url, kind: .epub, "EPUB cortado em \(length) de \(data.count)")
            #expect(text?.segments.isEmpty == true, "EPUB cortado em \(length): deu texto de um zip incompleto")
        }
        var generator = SeededGenerator(state: 31)
        for round in 0..<150 {
            var damaged = data
            damaged[Int.random(in: 0..<damaged.count, using: &generator)] ^= UInt8.random(in: 1...255, using: &generator)
            let url = try write(damaged, named: "trocado-\(round).epub", in: folder)
            _ = extractNeverThrows(url, kind: .epub, "EPUB com byte trocado (rodada \(round))")
        }
    }

    @Test("o PDF protegido por senha, ou que proíbe copiar, não dá texto nem erro; o mesmo PDF sem proteção dá")
    func protectedPDF() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let open = folder.appendingPathComponent("aberto.pdf")
        let locked = folder.appendingPathComponent("com-senha.pdf")
        let noCopy = folder.appendingPathComponent("sem-copiar.pdf")
        DocumentFixtures.writePDF(["Texto que a busca pode ler"], to: open)
        DocumentFixtures.writePDF(["Texto que a busca não pode ler"], to: locked, userPassword: "segredo")
        DocumentFixtures.writePDF(["Texto que a busca não pode ler"], to: noCopy, allowsCopying: false)
        // Controles: sem eles, "vazio" poderia ser só um PDF que não foi gerado direito.
        #expect(PDFDocument(url: locked)?.isLocked == true, "o PDF de teste com senha não ficou protegido")
        #expect(PDFDocument(url: noCopy)?.allowsCopying == false, "o PDF de teste sem cópia permite copiar")
        #expect(extractNeverThrows(open, kind: .pdf, "PDF sem proteção")?.segments.count == 1)
        #expect(extractNeverThrows(locked, kind: .pdf, "PDF com senha")?.segments.isEmpty == true)
        #expect(extractNeverThrows(noCopy, kind: .pdf, "PDF sem cópia")?.segments.isEmpty == true)
        // Protegido e estragado ao mesmo tempo: cortado em vários pontos continua sem texto, sem erro e sem queda.
        let data = try Data(contentsOf: locked)
        for length in Set((0..<20).map { data.count * $0 / 20 } + [data.count - 1]) {
            let url = try write(data.prefix(length), named: "com-senha-cortado-\(length).pdf", in: folder)
            #expect(
                extractNeverThrows(url, kind: .pdf, "PDF com senha cortado em \(length)")?.segments.isEmpty == true,
                "PDF com senha cortado em \(length) de \(data.count): deu texto")
        }
    }

    @Test("documento com a extensão trocada (EPUB lido como PDF e o contrário) não dá texto nem erro")
    func wrongKind() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("a.pdf")
        let epub = folder.appendingPathComponent("b.epub")
        DocumentFixtures.writePDF(["Uma página"], to: pdf)
        try DocumentFixtures.writeEPUB(chapters: [("Um", "Texto.")], to: epub)
        #expect(extractNeverThrows(pdf, kind: .epub, "PDF lido como EPUB")?.segments.isEmpty == true)
        #expect(extractNeverThrows(epub, kind: .pdf, "EPUB lido como PDF")?.segments.isEmpty == true)
    }
}

@Suite("Busca em mural com estrutura quebrada", .timeLimit(.minutes(2)))
struct CorruptedBoardSearchTests {
    private let boardID = BoardID()

    /// Mural que a importação ou o iCloud não deveriam entregar, mas que a busca tem de aguentar se entregarem: id repetido, pai que
    /// não existe, pai que não é pasta, pasta dentro de si mesma e duas pastas uma dentro da outra.
    private func brokenBoard() -> Board {
        let a = UUID()
        let b = UUID()
        let repeated = UUID()
        let note = BoardItem(id: UUID(), kind: .text, title: "nota", text: "casa azul")
        var items: [BoardItem] = [
            BoardItem(id: a, kind: .folder, title: "A", parentID: b),
            BoardItem(id: b, kind: .folder, title: "B", parentID: a),
            BoardItem(id: repeated, kind: .text, title: "repetido um", parentID: a, text: "casa verde"),
            BoardItem(id: repeated, kind: .text, title: "repetido dois", parentID: b, text: "casa roxa"),
            BoardItem(kind: .text, title: "órfão", parentID: UUID(), text: "casa vermelha"),
            BoardItem(kind: .text, title: "pai que não é pasta", parentID: note.id, text: "casa preta"),
        ]
        let selfParent = UUID()
        items.append(BoardItem(id: selfParent, kind: .folder, title: "Eu mesmo", parentID: selfParent))
        items.append(note)
        // Uma cadeia de 30 pastas: o caminho mostrado é cortado em 8 níveis.
        var parent: UUID?
        for level in 0..<30 {
            let folder = BoardItem(kind: .folder, title: "Nível \(level)", parentID: parent)
            items.append(folder)
            parent = folder.id
        }
        items.append(BoardItem(kind: .text, title: "no fundo", parentID: parent, text: "casa dourada"))
        return Board(items: items)
    }

    @Test("os documentos de busca de um mural quebrado saem sem cair, sem laço e com o caminho cortado em 8 níveis")
    func documentsSurviveABrokenStructure() async {
        let board = brokenBoard()
        let documents = SearchDocument.documents(for: board, boardID: boardID, boardName: "Quebrado", updatedAt: .now)
        #expect(documents.count == board.items.count + 1, "um documento por cartão mais o do mural")
        #expect(documents.allSatisfy { $0.path.count <= 8 })
        let index = SearchIndex()
        await index.replace(boardID: boardID, board: board, name: "Quebrado", updatedAt: .now)
        let results = await index.search(SearchQuery(parsing: "casa"))
        // Dois cartões têm o mesmo id, mas a busca os trata como dois documentos (a identidade é do índice por mural).
        #expect(results.totalHits >= 5, "\(results.totalHits)")
        _ = await index.boardIDs(matching: SearchQuery(parsing: "pasta:A"))
        _ = await index.tagSummary()
    }
}
