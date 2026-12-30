import Foundation
import Testing

@testable import MuralKit

/// A tabela criada no mural: o que se digita vira valor sem mexer no resto, e a tabela em Markdown entra e sai igual.
@MainActor
@Suite("Tabela criada no mural")
struct NativeTableTests {
    private let brazil = Locale(identifier: "pt_BR")
    private let unitedStates = Locale(identifier: "en_US")

    private func table(_ columns: [[String]], locale: Locale? = nil) -> TableSnapshot {
        var table = TableSnapshot.blank(rows: columns.map(\.count).max() ?? 0, columns: columns.count)
        for (column, texts) in columns.enumerated() {
            for (row, text) in texts.enumerated() { table.setText(text, row: row, column: column, locale: locale ?? brazil) }
        }
        return table
    }

    private func shown(_ table: TableSnapshot, column: Int, locale: Locale? = nil) -> [String] {
        table.rows.indices.map { table.text(row: $0, column: column, locale: locale ?? brazil) }
    }

    @Test("O que se digita vira número, data ou texto, e nenhum algarismo digitado some da tela")
    func typing() {
        let typed = table([["1,5", "2", "3,25"], ["007", "abc", ""], ["31/01/2026", "01/02/2026", ""]])
        #expect(typed.columns.map(\.kind) == [.number, .text, .date])
        #expect(typed.rows.map { $0[0] } == [.number(1.5), .number(2), .number(3.25)])
        #expect(shown(typed, column: 0) == ["1,50", "2,00", "3,25"])
        #expect(typed.rows[0][1] == .text("007") && typed.rows[2][1] == .empty)
        #expect(table([["1.5"]]).rows[0][0] == .number(1.5), "no Mac em português, 1.5 só pode ser um e meio")
        #expect(table([["1.500"]]).rows[0][0] == .number(1_500))
        #expect(table([["1.500"]], locale: unitedStates).rows[0][0] == .number(1.5))
        #expect(shown(table([["2026"]]), column: 0) == ["2026"])
        #expect(table([["1,6e-19", "2"]]).rows[0][0] == .number(1.6e-19))
    }

    @Test("Trocar uma célula não relê as outras: o valor inteiro delas fica, mesmo com menos casas na tela")
    func editingKeepsOtherValues() {
        var edited = TableSnapshot(
            columns: [.init(name: "V", kind: .number, format: .init(decimals: 1))], rows: [[.number(1.23456789)], [.number(2)]],
            isNative: true)
        edited.setText("7", row: 1, column: 0, locale: brazil)
        #expect(edited.rows == [[.number(1.23456789)], [.number(7)]])
        edited.setText("", row: 1, column: 0, locale: brazil)
        #expect(edited.rows[1] == [.empty] && edited.columns[0].kind == .number)
    }

    @Test("O maior texto que cabe entra inteiro; com uma letra a mais, a célula e o nome da coluna ficam como estavam (A8)")
    func oversizedTextIsNeverCut() {
        let fits = String(repeating: "v", count: TableSnapshot.maximumTextCharacters)
        var edited = TableSnapshot.blank(rows: 1, columns: 1)
        edited.setText(fits, row: 0, column: 0, locale: brazil)
        edited.rename(column: 0, to: fits)
        #expect(edited.rows == [[.text(fits)]] && edited.columns[0].name == fits && edited.isValid)
        let full = edited
        edited.setText("w" + fits, row: 0, column: 0, locale: brazil)
        edited.rename(column: 0, to: "w" + fits)
        #expect(edited == full)
    }

    @Test("Um número de outro tipo fica como a pessoa digitou, em vez de aparecer com a moeda da coluna")
    func mixedStyles() {
        let money = table([["R$ 5,00", "10%", "3"]])
        #expect(money.rows == [[.number(5)], [.text("10%")], [.number(3)]] && shown(money, column: 0)[2].contains("3,00"))
        // Sem símbolo, o número é do tipo da coluna, como no Excel.
        #expect(table([["10%", "30", "2,5"]]).rows == [[.number(0.1)], [.number(0.3)], [.number(0.025)]])
        var single = table([["R$ 5,00"]])
        single.setText("30", row: 0, column: 0, locale: brazil)
        #expect(single.rows == [[.number(30)]] && single.columns[0].format?.currencyCode == "BRL")
        #expect(shown(table([["2024", "2025", "1.000"]]), column: 0) == ["2024", "2025", "1000"])
        #expect(shown(table([["500", "1.000"]]), column: 0) == ["500", "1.000"])
        #expect(shown(money, column: 0)[1] == "10%")
        #expect(table([["10%"]]).rows == [[.number(0.1)]] && shown(table([["10%"]]), column: 0) == ["10%"])
        #expect(table([["texto", "10%"]]).columns[0].kind == .text)
    }

    @Test("Linhas e colunas entram e saem no lugar certo, e o gráfico acompanha as colunas dele")
    func structure() {
        var edited = table([["a", "b"], ["1", "2"], ["3", "4"]])
        edited.chart = .init(kind: .bar, category: 0, values: [1])
        edited.chart?.errors = [1: 2]
        edited.showsChart = true
        edited.insertColumn(at: 1)
        #expect(edited.columns.count == 4 && edited.rows[0] == [.text("a"), .empty, .number(1), .number(3)])
        #expect(edited.chart?.values == [2] && edited.chart?.category == 0 && edited.chart?.errors == [2: 3])
        #expect((0..<4).map { edited.chart?.uses($0) } == [true, false, true, true])
        edited.removeColumn(at: 0)
        #expect(edited.chart?.values == [1] && edited.chart?.category == nil && edited.chart?.errors == [1: 2])
        edited.removeColumn(at: 1)
        #expect(edited.chart == nil && !edited.showsChart && edited.rows[1] == [.empty, .number(4)])
        edited.insertRow(at: 1)
        #expect(edited.rows.count == 3 && edited.rows[1] == [.empty, .empty])
        edited.removeRow(at: 0)
        #expect(edited.rows == [[.empty, .empty], [.empty, .number(4)]])
    }

    @Test("Há sempre uma linha e uma coluna, e a tabela para no tamanho máximo dela")
    func limits() {
        var small = TableSnapshot.blank(rows: 1, columns: 1)
        small.removeRow(at: 0)
        small.removeColumn(at: 0)
        #expect(small.rows.count == 1 && small.columns.count == 1)
        var large = TableSnapshot.blank(rows: 50, columns: 10)
        large.insertRow(at: 0)
        large.insertColumn(at: 0)
        large.setText("x", row: 99, column: 0)
        #expect(large.rows.count == 50 && large.columns.count == 10 && large.isValid)
        let wide = TableSnapshot(columns: Array(repeating: .init(), count: 11), rows: [], isNative: true)
        #expect(!wide.isValid)
    }

    @Test("Uma tabela em Markdown vira tabela, e volta igual ao ser copiada como Markdown")
    func markdown() throws {
        let text = """
            | Item | Valor | A \\| B |
            | --- | ---: | :-: |
            | Mesa | 1.234,5 | x |
            |  | 2 | **y** |
            """
        let read = try #require(TableText.markdownTable(text, locale: brazil))
        #expect(read.isNative && read.columns.map(\.name) == ["Item", "Valor", "A | B"])
        #expect(read.rows == [[.text("Mesa"), .number(1_234.5), .text("x")], [.empty, .number(2), .text("**y**")]])
        #expect(TableText.markdownTable(read.markdown(locale: brazil), locale: brazil) == read)
        #expect(TableText.markdownTable("| A |\r\n|---|\r\n| 1 |\r\n", locale: brazil)?.rows == [[.number(1)]])
    }

    @Test(
        "Barras numa célula, com invertidas antes ou no fim, voltam iguais do Markdown",
        arguments: [#"a\|b"#, #"\\|"#, #"|\"#, #"C:\"#, #"a|b\|\\|c\"#, "$|x|$", "||"])
    func markdownKeepsSlashes(_ text: String) throws {
        var table = TableSnapshot.blank(rows: 1, columns: 2)
        table.rename(column: 0, to: text)
        table.setText(text, row: 0, column: 0)
        table.setText("fim", row: 0, column: 1)
        let read = try #require(TableText.markdownTable(table.markdown(locale: brazil), locale: brazil))
        #expect(read.columns.map(\.name) == [text, ""] && read.rows == [[.text(text), .text("fim")]])
    }

    @Test(
        "O que não é só uma tabela continua nota",
        arguments: [
            "| A |\n| --- |", "| A | B |\n| --- |\n| 1 | 2 |", "Texto\n| A |\n| --- |\n| 1 |", "| A |\n| 1 |\n| 2 |", "", "|\n|\n|",
            "| A |\n| --- |\n| 1 | 2 |", "| A |\n| --- |\n| 1 |\n\n| B |\n| --- |\n| 2 |",
        ])
    func notOnlyATable(_ text: String) {
        #expect(TableText.markdownTable(text, locale: brazil) == nil)
    }

    @Test("Grande demais para se editar continua nota")
    func tooLargeStaysANote() async throws {
        #expect(TableText.markdownTable("| A |\n| --- |" + String(repeating: "\n| 1 |", count: 51)) == nil)
        #expect(TableText.markdownTable("| A |\n| --- |" + String(repeating: "\n| 1 |", count: 50)) != nil)
        let wide = String(repeating: "| 1 ", count: 11) + "|"
        #expect(TableText.markdownTable("\(wide)\n\(String(repeating: "| - ", count: 11))|\n\(wide)") == nil)

        // Aspas, barras e Unicode que passam de 850 KB após escape JSON não podem criar tabela inválida (A5).
        let itemsURL = FileManager.default.temporaryDirectory.appendingPathComponent("MuralA5-\(UUID().uuidString)/Items")
        try FileManager.default.createDirectory(at: itemsURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: itemsURL.deletingLastPathComponent()) }
        for payload in [
            String(repeating: "\"", count: 30_000),
            String(repeating: "\\", count: 30_000),
            String(repeating: "é", count: 30_000),
        ] {
            let markdown = "|A|\n|---|\n" + String(repeating: "|\(payload)|\n", count: 15)
            if let table = TableText.markdownTable(markdown) {
                #expect(table.isValid)
                try await BoardPortablePackageService().validateBoard(
                    Board(items: [BoardItem(kind: .table, title: "T", table: table)]), itemsURL: itemsURL)
            }
        }
        // Um TableSnapshot já acima do teto é recusado também no BoardModel.addTable.
        let oversized = TableSnapshot(
            columns: [.init(name: "A", kind: .text)],
            rows: Array(repeating: [.text(String(repeating: "\"", count: 30_000))], count: 15),
            isNative: true)
        #expect(!oversized.isValid)
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        #expect(model.addTable(TableImport(table: oversized), title: "Grande") == nil)
        #expect(model.lastError != nil && model.board.items.isEmpty)
        // fitted() só reduz linhas por estouro de bytes JSON, nunca por outro campo inválido (ex.: nome de coluna longo).
        let longHeader = TableSnapshot(
            columns: [.init(name: String(repeating: "H", count: TableSnapshot.maximumTextCharacters + 1), kind: .text)],
            rows: [[.text("ok")]])
        #expect(longHeader.fitted().table.rows == [[.text("ok")]])
    }

    @Test("A tabela do mural vai e volta pelo arquivo, pede o formato 25, e a colada segue no 24")
    func format() throws {
        let native = BoardItem(kind: .table, title: "T", table: table([["1"]]))
        let decoded = try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(native))
        #expect(decoded == native && decoded.table?.isNative == true)
        #expect(Board(items: [native]).formatVersion == 25)
        let pasted = BoardItem(kind: .table, title: "T", table: TableSnapshot(columns: [.init()], rows: [[.number(1)]]))
        #expect(Board(items: [pasted]).formatVersion == 24)
        #expect(String(decoding: try JSONEncoder().encode(pasted), as: UTF8.self).contains("isNative") == false)
    }

    @Test("O mural só edita a tabela criada nele, e desfazer devolve a célula")
    func model() throws {
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        let native = try #require(model.addTable(TableImport(table: .blank()), title: "T"))
        let before = model.snapshot(itemIDs: [native.id])
        var changed = TableSnapshot.blank()
        changed.setText("5", row: 0, column: 0)
        #expect(model.setTable(changed, for: native.id))
        #expect(!model.setTable(changed, for: native.id))
        let edit = try #require(model.edit(since: before))
        _ = model.revert(edit)
        #expect(model.item(id: native.id)?.table == .blank())

        let pasted = TableSnapshot(columns: [.init()], rows: [[.number(1)]])
        let imported = try #require(model.addTable(TableImport(table: pasted), title: "Excel"))
        #expect(!model.setTable(changed, for: imported.id))
        #expect(!model.setTable(pasted, for: native.id))
        #expect(model.item(id: imported.id)?.table == pasted)
    }

    @Test("Uma edição que passa do tamanho de um cartão não entra, e a pessoa é avisada (M3)")
    func oversizedEditWarns() throws {
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        let native = try #require(model.addTable(TableImport(table: .blank()), title: "T"))
        #expect(!model.setTable(.blank(), for: native.id) && model.lastError == nil, "controle: sem mudança não há aviso")
        let oversized = TableSnapshot(
            columns: [.init(name: "A", kind: .text)], rows: Array(repeating: [.text(String(repeating: "\"", count: 30_000))], count: 15),
            isNative: true)
        #expect(!model.setTable(oversized, for: native.id))
        #expect(model.lastError != nil && model.item(id: native.id)?.table == .blank())
    }
}
