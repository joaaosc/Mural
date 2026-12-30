import AppKit
import Foundation
import MuralBook
import MuralKit
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Mural

@Suite("Cartões de tabela numa sessão", .serialized)
@MainActor
struct BoardWindowSessionTableTests {
    struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager

        /// Uma ação com a entrada de desfazer dela, como um evento da janela.
        @MainActor func grouped(_ action: () async -> Void) async {
            undo.beginUndoGrouping()
            await action()
            undo.endUndoGrouping()
        }
    }

    static func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralTables-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Tabelas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        try makeReady(session)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(directory: directory, session: session, model: try #require(session.model), undo: undo)
    }

    /// O mural só aceita cartões depois de a tela dizer o tamanho dela.
    static func makeReady(_ session: BoardWindowSession) throws {
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        try #require(session.restorationPhase == .ready)
    }

    private func pasteboard(_ text: String, png: Bool = false) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // O Excel copia as células também como imagem: só a presença dela já desviava a colagem.
        if png { pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png) }
        return pasteboard
    }

    private static let cells = "Mês\tValor\r\nJaneiro\t1.234,56\r\nFevereiro\t2.345,60"

    @Test("Células do Excel com vírgula decimal viram um cartão de tabela, mesmo com a imagem delas junto; desfazer tira, refazer devolve")
    func pastedCells() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = pasteboard(Self.cells, png: true)
        defer { source.releaseGlobally() }
        let content = PasteboardImporter.read(from: source)
        guard case .table = content else {
            Issue.record("As células deveriam chegar como tabela, e não \(content)")
            return
        }
        await fixture.grouped { await fixture.session.importPasted(content, into: nil, animation: nil) }
        let item = try #require(fixture.model.board.items.last)
        #expect(item.kind == .table && item.title == "Tabela")
        #expect(item.table?.rows == [[.text("Janeiro"), .number(1234.56)], [.text("Fevereiro"), .number(2345.6)]])
        #expect(fixture.undo.undoActionName == "Adicionar Tabela")
        fixture.undo.undo()
        #expect(fixture.model.item(id: item.id) == nil)
        fixture.undo.redo()
        #expect(fixture.model.item(id: item.id)?.table == item.table)
    }

    @Test("Mostrar como Gráfico usa o gráfico sugerido, com uma entrada de desfazer; editar muda só o gráfico; copiar leva as células")
    func chartOfTheCard() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = pasteboard(Self.cells)
        defer { source.releaseGlobally() }
        await fixture.grouped {
            await fixture.session.importPasted(PasteboardImporter.read(from: source), into: nil, animation: nil)
        }
        let item = try #require(fixture.model.board.items.last)
        var table: TableSnapshot? { fixture.model.item(id: item.id)?.table }
        await fixture.grouped { fixture.session.showTable(asChart: true, for: item.id) }
        #expect(table?.shownChart == .init(kind: .bar, category: 0, values: [1]) && table?.rows == item.table?.rows)
        #expect(fixture.undo.undoActionName == "Mudar Gráfico")
        fixture.session.editChart(of: item.id)
        var chart = try #require(fixture.session.chartEditing?.chart)
        (chart.kind, chart.title) = (.pie, "Vendas")
        await fixture.grouped { fixture.session.setChart(chart, isShown: true, for: item.id) }
        #expect(table?.shownChart?.kind == .pie)
        fixture.undo.undo()
        #expect(table?.shownChart?.kind == .bar)
        fixture.undo.undo()
        #expect(table == item.table)

        let copied = pasteboard("")
        defer { copied.releaseGlobally() }
        PasteboardExporter.copy(item, from: fixture.model, to: copied)
        #expect(TableText.pasted(try #require(copied.string(forType: .string)))?.table == item.table)
    }

    @Test("Exportar grava o CSV com a marca de UTF-8 e o gráfico em PNG com o dobro da resolução")
    func exports() async throws {
        var table = TableSnapshot.preview
        let csv = try await BoardWindowSession.writeCSV(table, name: "Vendas")
        defer { try? FileManager.default.removeItem(at: csv.deletingLastPathComponent()) }
        let data = try Data(contentsOf: csv)
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]) && csv.lastPathComponent == "Vendas.csv")
        #expect(try TableText.table(fromCSV: data).table.rows.count == table.rows.count)

        #expect(BoardWindowSession.chartImage(of: table, title: "Vendas") == nil)
        for kind in TableSnapshot.Chart.Kind.allCases {
            table.chart = .init(kind: kind, category: 0, values: [1], unit: "R$")
            let image = try #require(BoardWindowSession.chartImage(of: table, title: "Vendas"))
            #expect(image.width == 1_440 && image.height == 900)
        }
    }

    @Test("Mudar o tamanho do cartão tem uma entrada de desfazer, também quando o canto puxado muda a posição")
    func resizing() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = pasteboard(Self.cells)
        defer { source.releaseGlobally() }
        await fixture.grouped {
            await fixture.session.importPasted(PasteboardImporter.read(from: source), into: nil, animation: nil)
        }
        let item = try #require(fixture.model.board.items.last)
        var current: BoardItem? { fixture.model.item(id: item.id) }
        await fixture.grouped { fixture.session.resize(item.id, to: BoardSize(width: 700, height: 300)) }
        #expect(current?.size == BoardSize(width: 700, height: 300) && fixture.undo.undoActionName == "Mudar Tamanho")
        let origin = BoardPoint(x: item.position.x - 100, y: item.position.y - 50)
        await fixture.grouped { fixture.session.resize(item.id, to: BoardSize(width: 800, height: 350), at: origin) }
        #expect(current?.size == BoardSize(width: 800, height: 350) && current?.position == origin)
        fixture.undo.undo()
        #expect(current?.size == BoardSize(width: 700, height: 300) && current?.position == item.position)
        fixture.undo.undo()
        #expect(current == item)
    }

    @Test("O painel de exportar oferece só o tipo do arquivo pronto, com a extensão no nome, e não abre numa pasta qualquer")
    func savePanel() {
        let folder = FileManager.default.temporaryDirectory
        let files: [(name: String, type: UTType)] = [("Vendas 2.5.csv", .commaSeparatedText), ("Gráfico.png", .png), ("Nota.pdf", .pdf)]
        for file in files {
            let panel = FileExportController.savePanel(
                for: folder.appendingPathComponent(file.name), contentType: file.type, identifier: "teste.\(UUID().uuidString)")
            #expect(panel.allowedContentTypes == [file.type] && panel.showsContentTypes == false)
            #expect(panel.nameFieldStringValue == file.name && !panel.isExtensionHidden)
            #expect(panel.directoryURL?.lastPathComponent == "Downloads" && panel.directoryURL?.path.contains("/Containers/") == false)
        }
        let notes = FileExportController.savePanel(for: folder.appendingPathComponent("Notas"), contentType: .folder, identifier: "teste")
        #expect(notes.allowedContentTypes.isEmpty && notes.nameFieldStringValue == "Notas")
    }

    @Test("Exportar grava os bytes e as etiquetas, substitui o que havia e não estraga nada quando a pasta não deixa gravar")
    func savingTheFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MuralSalvar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let source = try await BoardWindowSession.writeCSV(.preview, name: "Vendas")
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        let destination = folder.appendingPathComponent("Outro nome.csv")
        try Data("velho".utf8).write(to: destination)
        try await FileExportController.save(source, to: destination, tags: ["Vendas"], hidesExtension: true)
        let marks = try destination.resourceValues(forKeys: [.tagNamesKey, .hasHiddenExtensionKey])
        #expect(marks.tagNames == ["Vendas"] && marks.hasHiddenExtension == true)
        let saved = try Data(contentsOf: destination)
        #expect(try saved == Data(contentsOf: source) && saved.starts(with: [0xEF, 0xBB, 0xBF]))
        // A pasta das notas com imagens passa pelo mesmo caminho.
        let notes = folder.appendingPathComponent("Notas")
        try await FileExportController.save(source.deletingLastPathComponent(), to: notes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: notes.path) == ["Vendas.csv"])
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        await #expect(throws: (any Error).self) {
            try await FileExportController.save(source, to: folder.appendingPathComponent("Novo.csv"))
        }
        #expect(try Data(contentsOf: destination) == saved)
    }

    @Test("Fechar a janela logo depois de Exportar não apaga o arquivo no meio da gravação")
    func closingWhileSaving() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MuralFechar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try await BoardWindowSession.writeCSV(.preview, name: "Vendas")
        let bytes = try Data(contentsOf: source)
        let exporter = FileExportController()
        var failed = false
        exporter.onFailure = { _ in failed = true }
        let notice = SessionNotice(title: "T", message: "M")
        #expect(exporter.present(source, contentType: .commaSeparatedText, failure: notice))
        let destination = folder.appendingPathComponent("Vendas.csv")
        let saving = try #require(exporter.save(to: destination, failure: notice))
        exporter.finish()
        await saving.value
        #expect(!failed && exporter.document == nil)
        #expect(try Data(contentsOf: destination) == bytes)
        #expect(!FileManager.default.fileExists(atPath: source.deletingLastPathComponent().path))
    }

    @Test("Imagem sem texto tabulado (o gráfico do Excel) segue imagem, e texto com uma tabulação solta segue texto")
    func otherContentIsUnchanged() {
        let chart = pasteboard("Vendas por mês", png: true)
        defer { chart.releaseGlobally() }
        if case .data(_, "png", .image, _) = PasteboardImporter.read(from: chart) {
        } else {
            Issue.record("O gráfico deveria seguir imagem")
        }
        let text = pasteboard("Uma frase\tcom tabulação\ne outra sem")
        defer { text.releaseGlobally() }
        if case .text = PasteboardImporter.read(from: text) {} else { Issue.record("O texto deveria seguir texto") }
    }

    @Test("Colar como Nota mantém o texto da tabela, letra por letra")
    func pasteAsNote() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = pasteboard("a\tb\n1\t2")
        defer { source.releaseGlobally() }
        await fixture.grouped { fixture.session.pasteAsNote(from: source) }
        #expect(fixture.model.board.items.last?.kind == .text)
        #expect(fixture.model.board.items.last?.text == "a\tb\n1\t2")
    }

    @Test("Vários arquivos com planilhas perguntam um por vez; cancelar um não leva o próximo, e o cartão entra na pasta pedida")
    func workbooksAreAskedOneAtATime() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let files = try ["Um", "Dois"].map { try workbook(named: $0, in: fixture.directory) }
        let folder = fixture.model.createFolder(named: "Contas", anchor: nil)
        let count = fixture.model.board.items.count
        await fixture.session.importPasted(.files(files), into: folder.id, animation: nil)
        let choices = fixture.session.workbookChoices
        #expect(choices.map(\.workbook.name) == ["Um", "Dois"] && fixture.model.board.items.count == count)
        fixture.session.finishChoice(try #require(choices.first), adding: nil, animation: nil)
        #expect(fixture.model.board.items.count == count && fixture.session.workbookChoices.map(\.id) == [choices[1].id])
        let sheet = try #require(choices[1].workbook.visibleSheets.last)
        let read = try await choices[1].workbook.table(from: sheet)
        await fixture.grouped { fixture.session.finishChoice(choices[1], adding: (read, sheet), animation: nil) }
        #expect(fixture.session.workbookChoices.isEmpty)
        let item = try #require(fixture.model.board.items.last)
        #expect(item.kind == .table && item.parentID == folder.id && item.title == "Dois – Fevereiro")
        #expect(item.table?.rows == [[.number(2)]])
        #expect(fixture.undo.undoActionName == "Adicionar Tabela")
    }

    /// Um `.xlsx` mínimo com duas planilhas, cada uma com um número.
    private func workbook(named name: String, in directory: URL) throws -> URL {
        let folder = directory.appendingPathComponent("\(name)-partes")
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        func sheet(_ value: Int) -> String { "<worksheet><sheetData><row><c><v>\(value)</v></c></row></sheetData></worksheet>" }
        let parts = [
            "xl/workbook.xml":
                "<workbook xmlns:r=\"\(office)\"><sheets><sheet name=\"Janeiro\" r:id=\"a\"/><sheet name=\"Fevereiro\" r:id=\"b\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels":
                "<Relationships><Relationship Id=\"a\" Type=\"\(office)/worksheet\" Target=\"1.xml\"/>"
                + "<Relationship Id=\"b\" Type=\"\(office)/worksheet\" Target=\"2.xml\"/></Relationships>",
            "xl/1.xml": sheet(1), "xl/2.xml": sheet(2),
        ]
        for (path, content) in parts {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        let destination = directory.appendingPathComponent("\(name).xlsx")
        try ZipArchive.writeStored(folder: folder, to: destination)
        return destination
    }

    // MARK: Tabela criada no mural

    @Test("Nova Tabela abre a página dela; a célula digitada vira valor com uma entrada de desfazer")
    func nativeTable() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.table) }
        let id = try #require(created)
        var table: TableSnapshot? { fixture.model.item(id: id)?.table }
        #expect(table == .blank() && fixture.session.path == [.item(id)])
        #expect(fixture.undo.undoActionName == "Nova Tabela")

        fixture.session.setCellDraft(TableCellDraft(place: .init(row: nil, column: 0), text: "Preço"), for: id)
        #expect(fixture.session.hasUnsavedChanges && table?.columns[0].name == "")
        await fixture.grouped { fixture.session.commitCellDraft() }
        fixture.session.setCellDraft(TableCellDraft(place: .init(row: 1, column: 0), text: "12"), for: id)
        // Inserir a linha não pode perder a célula que ainda estava sob o cursor.
        await fixture.grouped { fixture.session.editTable(id) { $0.insertRow(at: 0) } }
        #expect(table?.columns[0].name == "Preço" && table?.rows.count == 4 && table?.rows[2][0] == .number(12))
        #expect(fixture.undo.undoActionName == "Editar Tabela")
        fixture.undo.undo()
        #expect(table?.rows.count == 3 && table?.columns[0].name == "Preço" && table?.rows[1][0] == .empty)
    }

    @Test("Fechar a janela com o cursor na célula grava o que estava digitado")
    func closingKeepsTheCell() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.table) }
        let id = try #require(created)
        fixture.session.setCellDraft(TableCellDraft(place: .init(row: 0, column: 2), text: "fim"), for: id)
        await fixture.grouped { await fixture.session.prepareToClose() }
        #expect(fixture.model.item(id: id)?.table?.rows[0][2] == .text("fim"))
        #expect(!fixture.session.hasUnsavedChanges)
    }

    @Test("Texto grande demais para a célula é recusado com aviso, e o que já estava digitado vale (A8)", arguments: [0, nil])
    func oversizedDraftIsRefused(row: Int?) async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.table) }
        let id = try #require(created)
        let place = TableCellDraft.Place(row: row, column: 0)
        let fits = String(repeating: "z", count: TableSnapshot.maximumTextCharacters)
        #expect(fixture.session.setCellDraft(TableCellDraft(place: place, text: fits), for: id) && fixture.model.lastError == nil)
        #expect(!fixture.session.setCellDraft(TableCellDraft(place: place, text: fits + "!"), for: id))
        #expect(fixture.model.lastError != nil)
        await fixture.grouped { fixture.session.commitCellDraft() }
        #expect(fixture.model.item(id: id)?.table.map(place.text(in:)) == fits)
    }

    @Test("Colar numa célula um texto que não cabe devolve o campo ao que estava digitado (A8)")
    func oversizedPasteRestoresTheField() async throws {
        let fits = TableSnapshot.maximumTextCharacters
        var accepted: [String?] = []
        var refusals = 0
        let host = NSHostingView(
            rootView: NativeTableEditor(
                table: .blank(rows: 1, columns: 1), canEdit: true,
                onDraft: { draft in
                    guard (draft?.text.count ?? 0) <= fits else {
                        refusals += 1
                        return false
                    }
                    accepted.append(draft?.text)
                    return true
                }, onCommit: {}, onEdit: { _ in }
            ).frame(width: 400, height: 200))
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        var fields: [NSTextField] { Self.textFields(in: host) }
        await waitUntil("os campos aparecerem") { fields.count == 2 }
        let field = try #require(fields.last)
        #expect(window.makeFirstResponder(field))
        let editor = try #require(field.currentEditor() as? NSTextView)
        let everything = { NSRange(location: 0, length: (editor.string as NSString).length) }
        // O foco chega ao SwiftUI um instante depois do AppKit, e o que se digita antes disso não vira rascunho.
        await waitUntil("o foco chegar") {
            if accepted.isEmpty { editor.insertText("o", replacementRange: NSRange(location: 0, length: 0)) }
            return !accepted.isEmpty
        }
        editor.insertText("oi", replacementRange: everything())
        await waitUntil("o rascunho chegar") { accepted.last == "oi" }
        editor.insertText(String(repeating: "z", count: fits + 1), replacementRange: everything())
        await waitUntil("a recusa") { refusals == 1 }
        await waitUntil("o campo voltar") { field.stringValue == "oi" }
        #expect(accepted.last == "oi")
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        view.subviews.flatMap { ($0 as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? textFields(in: $0) }
    }

    @Test("Um lugar que não existe mais, ou uma tabela do Excel, não muda com o rascunho")
    func staleDraftChangesNothing() async throws {
        let fixture = try await Self.makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var created: UUID?
        await fixture.grouped { created = fixture.session.createCard(.table) }
        let id = try #require(created)
        fixture.session.setCellDraft(TableCellDraft(place: .init(row: 9, column: 0), text: "x"), for: id)
        await fixture.grouped { fixture.session.commitCellDraft() }
        #expect(fixture.model.item(id: id)?.table == .blank())

        await fixture.grouped {
            await fixture.session.importPasted(PasteboardImporter.read(from: pasteboard(Self.cells)), into: nil, animation: nil)
        }
        let pasted = try #require(fixture.model.board.items.last)
        fixture.session.setCellDraft(TableCellDraft(place: .init(row: 0, column: 0), text: "x"), for: pasted.id)
        await fixture.grouped { fixture.session.commitCellDraft() }
        #expect(fixture.model.item(id: pasted.id)?.table == pasted.table && pasted.table?.isNative == false)
    }

    @Test("Uma tabela em Markdown colada no mural vira tabela que se edita; um texto com uma tabela no meio continua nota")
    func pastedMarkdown() throws {
        let markdown = "| Item | Valor |\n| --- | ---: |\n| Mesa | 3 |"
        guard case .table(let read) = PasteboardImporter.read(from: pasteboard(markdown)) else {
            Issue.record("não virou tabela")
            return
        }
        #expect(read.table.isNative && read.table.columns.map(\.name) == ["Item", "Valor"])
        guard case .text = PasteboardImporter.read(from: pasteboard("Lista de compras\n\n\(markdown)")) else {
            Issue.record("deixou de ser nota")
            return
        }
    }

    @Test(
        "Um mural recebido com um número absurdo de casas decimais mostra os totais, com no máximo 15 (A9)",
        arguments: [Int.max, .min, 14])
    func totalsWithAbsurdDecimals(decimals: Int) throws {
        let table = TableSnapshot(
            columns: [.init(name: "V", kind: .number, format: .init(decimals: decimals))], rows: [[.number(1)], [.number(2)]])
        let read = try JSONDecoder().decode(TableSnapshot.self, from: JSONEncoder().encode(table))
        #expect(read.columns[0].format?.decimals == decimals && read.isValid, "controle: o valor chega até aqui")
        let mean = try #require(TableTotals.lines(of: read, locale: Locale(identifier: "pt_BR")).first).values[2]
        #expect(mean == (decimals < 0 ? "2" : "1,500000000000000"))
    }

    @Test("Os totais contam só os números da coluna, e a média ganha as casas que a coluna não mostra")
    func totals() throws {
        let columns: [TableSnapshot.Column] = [
            .init(name: "Item", kind: .text), .init(name: "Massa", kind: .number, format: .init(decimals: 0)),
            .init(name: "Uma", kind: .number),
        ]
        let table = TableSnapshot(
            columns: columns,
            rows: [
                [.text("a"), .number(1), .number(7)], [.text("b"), .number(2), .empty], [.text("c"), .text("perdido"), .empty],
                [.text("d"), .number(4), .empty],
            ])
        let lines = TableTotals.lines(of: table, locale: Locale(identifier: "pt_BR"))
        #expect(lines.map(\.id) == [1, 2] && lines.map(\.omitted) == [1, 3])
        #expect(try #require(lines.first).values == ["3", "7", "2,33", "2,00", "1", "4", "1,53"])
        #expect(lines.last?.values == ["1", "7", "7", "7", "7", "7", "–"])
        #expect(TableTotals.measures.count == lines[0].values.count)
        #expect(!TableTotals.hasNumbers(TableSnapshot.blank(rows: 2, columns: 2)))
    }

    @Test("Editor de gráfico detecta antes de salvar quando a tabela já está no limite de 850 KB")
    func chartEditorRejectsChartOverEncodedByteLimit() {
        let longText = String(repeating: "a", count: 1_000)
        var table = TableSnapshot(
            columns: [.init(name: "Texto", kind: .text), .init(name: "Valor", kind: .number)],
            rows: Array(repeating: [.text(longText), .number(1)], count: 900)
        ).fitted().table
        #expect(table.isValid)
        // Completa até ficar a poucos bytes do teto, onde um título longo ultrapassa `maximumEncodedBytes`.
        let encoder = JSONEncoder()
        while let bytes = try? encoder.encode(table).count, bytes + 120 < TableSnapshot.maximumEncodedBytes {
            let gap = TableSnapshot.maximumEncodedBytes - bytes - 60
            table = TableSnapshot(
                columns: table.columns,
                rows: table.rows + [[.text(String(repeating: "b", count: min(gap, 1_000))), .number(2)]])
        }
        #expect(table.isValid)
        let smallChart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1], title: "A")
        let hugeChart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1], title: String(repeating: "x", count: 900))
        #expect(!ChartEditorSheet.tableFits(table, chart: hugeChart))
        #expect(ChartEditorSheet.tableFits(.preview, chart: smallChart))
    }
}
