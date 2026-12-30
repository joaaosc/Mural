import Foundation
import Testing

@testable import MuralKit

/// O cartão de tabela no domínio: leitura e gravação sem mudar valores, limites com a contagem do que ficou de fora e o formato 24.
@Suite("Tabela: modelo e formato")
struct TableSnapshotTests {
    private typealias Column = TableSnapshot.Column

    private static let day = Date(timeIntervalSinceReferenceDate: 819_936_000)

    static func sample() -> TableSnapshot {
        TableSnapshot(
            columns: [
                Column(name: "Mês"),
                Column(name: "Valor", kind: .number, format: .init(style: .currency, decimals: 2, usesGrouping: true, currencyCode: "BRL")),
                Column(name: "Dia", kind: .date),
            ],
            rows: [
                [.text("Janeiro"), .number(1234.56), .date(day)],
                [.text("Fevereiro"), .text("#DIV/0!"), .empty],
                [.text("2026"), .number(0.1), .date(day.addingTimeInterval(3_600))],
            ],
            chart: .init(kind: .bar, category: 0, values: [1], title: "Vendas", unit: "R$"), showsChart: true,
            source: .init(
                file: FileReferenceInfo(displayName: "Vendas.xlsx", bookmark: Data([1, 2]), path: "/Users/fulana/Vendas.xlsx"),
                sheet: "2026", readAt: day))
    }

    private static func item(_ table: TableSnapshot) -> BoardItem {
        BoardItem(kind: .table, title: "Vendas", table: table)
    }

    @Test("Vai e volta pelo JSON sem mudar um valor, e o texto que parece número continua texto")
    func roundTrip() throws {
        let item = Self.item(Self.sample())
        let decoded = try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(item))
        #expect(decoded.table == Self.sample())
        #expect(decoded.table?.rows[2][0] == .text("2026"))
        #expect(decoded == item)
    }

    @Test("Célula estranha vira vazia e gráfico estranho some, sem perder a tabela")
    func toleratesUnknownParts() throws {
        let json = #"""
            {"columns":[{"name":"A","kind":"text"},{"name":"B","kind":"number"}],
             "rows":[["a",true],[[1],{"x":1}],["b",2]],"chart":{"kind":"radar","values":[1]},"showsChart":true}
            """#
        let table = try JSONDecoder().decode(TableSnapshot.self, from: Data(json.utf8))
        #expect(table.rows == [[.text("a"), .empty], [.empty, .empty], [.text("b"), .number(2)]])
        #expect(table.chart == nil && !table.showsChart)
    }

    @Test("Número sem valor finito não derruba a gravação do mural")
    func nonFiniteNumbersAreWrittenAsEmpty() throws {
        let table = TableSnapshot(columns: [Column()], rows: [[.number(.infinity)], [.number(.nan)], [.number(1)]])
        let decoded = try JSONDecoder().decode(TableSnapshot.self, from: JSONEncoder().encode(table))
        #expect(decoded.rows == [[.empty], [.empty], [.number(1)]])
    }

    @Test("Linhas de tamanhos diferentes: a curta ganha células vazias e a longa ganha colunas; nada se perde")
    func unevenRowsKeepEveryCell() {
        let table = TableSnapshot(columns: [Column(name: "A")], rows: [[.number(1), .number(2), .number(3)], []])
        #expect(table.columns.count == 3)
        #expect(table.rows == [[.number(1), .number(2), .number(3)], [.empty, .empty, .empty]])
        #expect((0..<3).map(table.columnName) == ["A", "B", "C"])
        #expect(TableSnapshot.letters(26) == "AA" && TableSnapshot.letters(701) == "ZZ" && TableSnapshot.letters(702) == "AAA")
    }

    @Test("Gráfico que aponta para uma coluna que não existe é descartado")
    func chartOutOfRangeIsDropped() {
        for chart in [TableSnapshot.Chart(kind: .bar, category: 5, values: [0]), .init(kind: .pie, category: nil, values: [])] {
            let table = TableSnapshot(columns: [Column()], rows: [[.number(1)]], chart: chart, showsChart: true)
            #expect(table.chart == nil && !table.showsChart)
        }
    }

    // MARK: Limites

    @Test("Acima de 2.000 linhas ou 50 colunas, a tabela é encurtada e diz quanto ficou de fora")
    func rowAndColumnLimitsAreReported() {
        let rows = (0..<2_003).map { row in (0..<52).map { TableSnapshot.Value.number(Double(row * $0 % 7)) } }
        let fitted = TableSnapshot(columns: [], rows: rows).fitted()
        #expect(fitted.table.rows.count == 2_000 && fitted.table.columns.count == 50)
        #expect(fitted.omittedRows == 3 && fitted.omittedColumns == 2)
        #expect(fitted.table.isValid)
        #expect(!TableSnapshot(columns: [], rows: rows).isValid)
    }

    @Test("Acima de 850 KB, saem linhas do fim, contadas, e o resultado é aceito")
    func byteLimitIsReported() {
        let long = String(repeating: "ç", count: 1_000)
        let table = TableSnapshot(columns: [Column(name: "Texto")], rows: Array(repeating: [.text(long)], count: 600))
        let fitted = table.fitted()
        #expect(fitted.omittedRows > 0 && fitted.table.rows.count + fitted.omittedRows == 600)
        #expect(fitted.table.isValid && !table.isValid)
        let whole = Self.sample().fitted()
        #expect(whole.table == Self.sample() && whole.omittedRows == 0 && whole.omittedColumns == 0)
    }

    @Test("Célula não finita ou acima do limite, linha desalinhada e gráfico fora das colunas tornam a tabela inválida")
    func invalidCellsRaggedRowsAndOutOfRangeChartAreRejected() {
        #expect(!TableSnapshot(columns: [Column()], rows: [[.number(.nan)]]).isValid)
        #expect(!TableSnapshot(columns: [Column()], rows: [[.number(.infinity)]]).isValid)
        #expect(!TableSnapshot(columns: [Column()], rows: [[.number(-.infinity)]]).isValid)
        #expect(!TableSnapshot(columns: [Column()], rows: [[.date(Date(timeIntervalSinceReferenceDate: .infinity))]]).isValid)
        let tooLong = String(repeating: "a", count: TableSnapshot.maximumTextCharacters + 1)
        #expect(!TableSnapshot(columns: [Column()], rows: [[.text(tooLong)]], isNative: true).isValid)
        #expect(TableSnapshot(columns: [Column()], rows: [[.text(tooLong)]], isNative: false).isValid)

        var ragged = TableSnapshot(columns: [Column(name: "A")], rows: [[.number(1)]])
        ragged.columns.append(Column(name: "B"))
        #expect(!ragged.isValid)

        var badChart = TableSnapshot(columns: [Column(name: "A")], rows: [[.number(1)]])
        badChart.chart = .init(kind: .bar, category: nil, values: [2])
        #expect(!badChart.isValid)

        var orphanShowsChart = TableSnapshot(columns: [Column(name: "A")], rows: [[.number(1)]])
        orphanShowsChart.showsChart = true
        #expect(!orphanShowsChart.isValid)
    }

    @Test("Tabela gravada acima dos limites é recusada na leitura, antes de completar as linhas curtas; a linha curta dentro deles passa")
    func oversizedTablesAreRefusedWhileReading() throws {
        func decode(columns: Int, rows: [[Int]]) throws -> TableSnapshot {
            let names = Array(repeating: #"{"name":"A","kind":"number"}"#, count: columns).joined(separator: ",")
            return try JSONDecoder().decode(TableSnapshot.self, from: Data("{\"columns\":[\(names)],\"rows\":\(rows)}".utf8))
        }
        let wide = Array(repeating: 1, count: 51)
        #expect(throws: DecodingError.self) { try decode(columns: 1, rows: [wide, [1], [1]]) }
        #expect(throws: DecodingError.self) { try decode(columns: 51, rows: [[1]]) }
        #expect(throws: DecodingError.self) { try decode(columns: 1, rows: Array(repeating: [1], count: 2_001)) }
        #expect(try decode(columns: 2, rows: [[1], [1, 2]]).rows == [[.number(1), .empty], [.number(1), .number(2)]])
    }

    @Test("Em Markdown, uma célula comprida não enche de espaços as outras linhas")
    func markdownPaddingIsBounded() {
        let long = String(repeating: "a", count: 10_000)
        let table = TableSnapshot(columns: [Column(name: "Texto")], rows: [[.text(long)]] + Array(repeating: [.text("b")], count: 500))
        let text = table.markdown()
        #expect(text.count < 70_000 && text.contains("| \(long) |"))
    }

    // MARK: Texto

    @Test("Mostra número, dinheiro, porcentagem e data no idioma pedido, e a data não muda com o fuso")
    func displayText() {
        let brazil = Locale(identifier: "pt_BR")
        let table = Self.sample()
        #expect(table.text(row: 0, column: 1, locale: brazil).replacing("\u{a0}", with: " ") == "R$ 1.234,56")
        #expect(table.text(row: 1, column: 1, locale: brazil) == "#DIV/0!")
        #expect(table.text(row: 0, column: 2, locale: brazil) == "26/12/2026")
        #expect(table.text(row: 1, column: 2, locale: brazil).isEmpty)
        #expect(TableSnapshot.text(.number(2026), locale: brazil) == "2026")
        #expect(TableSnapshot.text(.number(0.235), format: .init(style: .percent, decimals: 1), locale: brazil) == "23,5%")
        #expect(TableSnapshot.text(.number(1234.5), format: .init(usesGrouping: true), locale: Locale(identifier: "en_US")) == "1,234.5")
    }

    // MARK: Formato, pacote e cópias

    @Test("Só o mural com tabela exige o formato 24, no disco e no iCloud; sem ela, volta aos mesmos bytes de antes")
    func formatVersion() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var board = Board(items: [BoardItem(kind: .text, title: "Nota", text: "oi")])
        let version = board.formatVersion
        let bytes = try encoder.encode(board)
        #expect(Board.tablesFormatVersion == 24 && version < 24)
        #expect(String(decoding: bytes, as: UTF8.self).contains("\"table\"") == false)

        let table = Self.item(Self.sample())
        board.add(table)
        #expect(board.formatVersion == 24 && board.requiredFormatVersion == 24 && board.syncFormatVersion == 24)
        _ = board.remove(id: table.id)
        #expect(board.formatVersion == version)
        #expect(try encoder.encode(board) == bytes)
    }

    @Test("O pacote aceita a tabela válida e recusa a que passa do limite, a sem dados e a guardada em outro tipo")
    func packageValidation() async throws {
        let items = FileManager.default.temporaryDirectory.appendingPathComponent("MuralTabela-\(UUID().uuidString)/Items")
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: items.deletingLastPathComponent()) }
        let service = BoardPortablePackageService()
        try await service.validateBoard(Board(items: [Self.item(Self.sample())]), itemsURL: items)

        let wide = TableSnapshot(columns: Array(repeating: Column(), count: 51), rows: [])
        for item in [
            Self.item(wide), BoardItem(kind: .table, title: "Sem dados"), BoardItem(kind: .text, title: "Nota", table: Self.sample()),
        ] {
            await #expect(throws: BoardPortablePackageError.invalidTable(item.id)) {
                try await service.validateBoard(Board(items: [item]), itemsURL: items)
            }
        }
    }

    @Test("O marcador e o caminho do arquivo de origem ficam neste Mac; a tabela inteira vai")
    func sourceLocalPartsAreNotShared() throws {
        let local = Self.item(Self.sample())
        let shared = SharedFieldPolicy.shared(local)
        #expect(shared.table?.source?.file == FileReferenceInfo(displayName: "Vendas.xlsx"))
        #expect(shared.table?.rows == local.table?.rows && shared.table?.chart == local.table?.chart)
        #expect(SharedFieldPolicy.preservingLocalFields(of: local, in: shared).table == local.table)

        let imported = try BoardImportNormalizer.normalize(Board(items: [local]), itemsURL: FileManager.default.temporaryDirectory)
        #expect(imported.items.first?.table?.source?.file == FileReferenceInfo(displayName: "Vendas.xlsx"))
        #expect(imported.items.first?.table?.rows == local.table?.rows)
    }
}
