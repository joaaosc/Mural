import Foundation
import MuralBook
import Testing

@testable import MuralKit

/// Arquivos de planilha soltos no mural: o que vira tabela, o que pergunta a planilha e o que segue como antes, com o motivo.
@Suite("Tabela: arquivos soltos no mural")
@MainActor
struct TableFileImportTests {
    /// Uma pasta fora da temporária: dali o app não cria referência a arquivo, que é a saída do que não pôde ser lido.
    private final class Scene {
        let root: URL
        let model: BoardModel

        @MainActor
        init() throws {
            root = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("MuralTabelas-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            model = BoardModel(
                board: Board(), store: BoardStore(directory: root.appendingPathComponent("Board.mural", isDirectory: true)),
                persistence: .deferred)
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func file(_ name: String, _ data: Data) throws -> URL {
            let url = root.appendingPathComponent(name)
            try data.write(to: url)
            return url
        }

        func fixture(_ name: String, as fileName: String) throws -> URL {
            let source = try #require(Bundle.module.url(forResource: name, withExtension: "xlsx", subdirectory: "Fixtures"))
            return try file(fileName, Data(contentsOf: source))
        }
    }

    @Test("CSV e TSV viram cartão de tabela com o nome do arquivo, sem copiar o arquivo para o mural")
    func textFiles() async throws {
        let scene = try Scene()
        let csv = try scene.file("Vendas.CSV", Data("Mês;Valor\nJan;1.234,56\nFev;2,5\n".utf8))
        let tsv = try scene.file("Notas.tsv", Data("Nome\tNota\nAna\t9\nBia\t8\n".utf8))
        let prepared = await scene.model.prepareFiles([csv, tsv])
        #expect(prepared.items.map(\.kind) == [.table, .table] && prepared.items.map(\.title) == ["Vendas", "Notas"])
        #expect(prepared.items[0].table?.rows == [[.text("Jan"), .number(1234.56)], [.text("Fev"), .number(2.5)]])
        #expect(prepared.items.allSatisfy { $0.fileName == nil && $0.table?.source == nil })
        #expect(prepared.notices.isEmpty && prepared.failures.isEmpty && prepared.workbooks.isEmpty)
        let created = scene.model.commit(prepared)
        #expect(created.count == 2 && scene.model.lastError == nil)
        #expect(scene.model.board.requiredFormatVersion == Board.tablesFormatVersion)
    }

    @Test("Arquivo com várias planilhas à vista espera a escolha; a oculta só é contada")
    func workbookAsksForTheSheet() async throws {
        let scene = try Scene()
        let prepared = await scene.model.prepareFiles([try scene.fixture("excel", as: "Vendas 2026.xlsx")])
        #expect(prepared.items.isEmpty && prepared.failures.isEmpty && prepared.notices.isEmpty)
        let workbook = try #require(prepared.workbooks.first)
        #expect(workbook.visibleSheets.map(\.name) == ["Vendas", "Outra"] && workbook.hiddenSheetCount == 1)
        #expect(workbook.file.suggestedSheet.name == "Vendas")
        let sheet = workbook.visibleSheets[1]
        let read = try await workbook.table(from: sheet)
        let item = try #require(scene.model.addTable(read, title: workbook.title(for: sheet), at: BoardPoint(x: 500, y: 400)))
        #expect(item.title == "Vendas 2026 – Outra" && item.kind == .table)
        #expect(scene.model.board.items.map(\.id) == [item.id] && scene.model.lastError == nil)
    }

    @Test("O arquivo do Numbers pergunta só pelas planilhas da pessoa, sem o resumo da exportação")
    func numbersWorkbook() async throws {
        let scene = try Scene()
        let prepared = await scene.model.prepareFiles([try scene.fixture("numbers", as: "Contas.xlsx")])
        let workbook = try #require(prepared.workbooks.first)
        #expect(workbook.visibleSheets.map(\.name) == ["Vendas", "Outra"] && workbook.hiddenSheetCount == 1)
    }

    @Test("Planilha que não pôde ser lida entra como referência ao arquivo, com o motivo")
    func unreadableFilesBecomeReferences() async throws {
        let cases: [(name: String, data: Data, error: TableImportError)] = [
            ("Antigo.xls", Data([0xD0, 0xCF, 0x11, 0xE0]), .protectedOrLegacy),
            ("Senha.xlsx", Data([0xD0, 0xCF, 0x11, 0xE0]), .protectedOrLegacy),
            ("Quebrado.xlsx", Data("nada".utf8), .unreadable), ("Contas.numbers", Data("PK".utf8), .numbersDocument),
        ]
        for (name, data, error) in cases {
            let scene = try Scene()
            let prepared = await scene.model.prepareFiles([try scene.file(name, data)])
            #expect(prepared.items.map(\.kind) == [.fileReference] && prepared.failures.isEmpty, "\(name)")
            #expect(prepared.notices == ["\(name): \(error.localizedDescription)"])
            scene.model.commit(prepared)
            #expect(scene.model.lastError == prepared.notices[0])
        }
    }

    @Test("CSV vazio segue o caminho de antes: falha com um motivo só")
    func emptyTextFile() async throws {
        let scene = try Scene()
        let prepared = await scene.model.prepareFiles([try scene.file("vazio.csv", Data())])
        #expect(prepared.items.isEmpty && prepared.failures == ["vazio.csv"] && prepared.notices.isEmpty)
    }

    @Test("Tabela maior que o cartão entra com as primeiras linhas e o aviso de quantas ficaram de fora")
    func omissionIsAnnounced() async throws {
        let scene = try Scene()
        let csv = "a,b\n" + (0..<2_010).map { "\($0),x" }.joined(separator: "\n")
        scene.model.commit(await scene.model.prepareFiles([try scene.file("grande.csv", Data(csv.utf8))]))
        #expect(scene.model.board.items.first?.table?.rows.count == 2_000)
        #expect(scene.model.lastError == "Esta tabela é maior do que um cartão guarda. Ficaram de fora: 10 linhas.")
        let both = TableImport(
            table: TableSnapshot(columns: [.init()], rows: [[.number(1)]]), title: "Total", omittedRows: 1, omittedColumns: 3)
        #expect(both.omissionNotice?.contains("1 linha") == true && both.omissionNotice?.contains("3 colunas") == true)
        #expect(scene.model.addTable(both, title: "Tabela")?.title == "Total")
        #expect(scene.model.lastError == both.omissionNotice)
    }

    @Test("XLSX com dados apenas em linhas ocultas não vira referência de arquivo e informa o motivo específico")
    func allHiddenWorkbookIsNotImportedAsFileReference() async throws {
        let scene = try Scene()
        let zip = try Self.makeSingleSheetXLSX(
            rowsXML: #"<row r="1" hidden="1"><c r="A1" t="inlineStr"><is><t>Confidencial</t></is></c></row>"#)
        let prepared = await scene.model.prepareFiles([try scene.file("Oculta.xlsx", zip)])
        #expect(prepared.items.isEmpty)
        #expect(prepared.workbooks.isEmpty)
        #expect(prepared.failures == ["Oculta.xlsx"])
        #expect(prepared.reasons == [TableImportError.allHidden.localizedDescription])
    }

    private static func makeSingleSheetXLSX(rowsXML: String) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MuralOculta-\(UUID().uuidString)")
        let destination = folder.appendingPathExtension("xlsx")
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: destination)
        }
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let files = [
            "xl/workbook.xml": "<workbook xmlns:r=\"\(office)\"><sheets><sheet name=\"Dados\" r:id=\"a\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels":
                "<Relationships><Relationship Id=\"a\" Type=\"\(office)/worksheet\" Target=\"/xl/p.xml\"/></Relationships>",
            "xl/p.xml": "<worksheet><sheetData>\(rowsXML)</sheetData></worksheet>",
        ]
        for (path, content) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        try ZipArchive.writeStored(folder: folder, to: destination)
        return try Data(contentsOf: destination)
    }
}
