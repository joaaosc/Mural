import Foundation
import Testing

@testable import MuralKit

/// O gráfico de uma tabela: o que se sugere, quais pontos entram e o que fica de fora, sem mudar os dados.
@Suite("Tabela: gráfico")
@MainActor
struct TableChartTests {
    private typealias Column = TableSnapshot.Column
    private let brazil = Locale(identifier: "pt_BR")

    private func table(_ columns: [Column], _ rows: [[TableSnapshot.Value]]) -> TableSnapshot {
        TableSnapshot(columns: columns, rows: rows)
    }

    @Test("A sugestão segue os dados: datas pedem linha, partes de 100 % pedem pizza, o resto barras")
    func suggestions() {
        let names = table(
            [Column(name: "Mês"), Column(name: "Valor (R$)", kind: .number)], [[.text("Jan"), .number(1)], [.text("Fev"), .number(2)]])
        #expect(names.suggestedChart() == .init(kind: .bar, category: 0, values: [1], unit: "R$"))
        let day = Date(timeIntervalSinceReferenceDate: 0)
        let dates = table([Column(name: "N", kind: .number), Column(name: "Dia", kind: .date)], [[.number(1), .date(day)]])
        #expect(dates.suggestedChart() == .init(kind: .line, category: 1, values: [0]))
        let percent = Column(name: "Parte", kind: .number, format: .init(style: .percent))
        let shares = table([Column(name: "Quem"), percent], [[.text("A"), .number(0.7)], [.text("B"), .number(0.3)]])
        #expect(shares.suggestedChart()?.kind == .pie)
        let changes = table([Column(name: "Quem"), percent], [[.text("A"), .number(1.7)], [.text("B"), .number(-0.7)]])
        #expect(changes.suggestedChart()?.kind == .bar)
        #expect(table([Column(name: "A"), Column(name: "B")], [[.text("x"), .text("y")]]).suggestedChart() == nil)
        #expect(table([Column(kind: .number)], [[.empty]]).suggestedChart() == nil)
        #expect(table([Column(kind: .number)], [[.number(3)]]).suggestedChart() == .init(kind: .bar, category: nil, values: [0]))
    }

    @Test("A unidade vem da moeda ou do que está entre parênteses no nome")
    func units() {
        let currency = TableSnapshot.NumberFormat(style: .currency, currencyCode: "BRL")
        let table = table(
            [
                Column(name: "Peso (kg)", kind: .number), Column(name: "Preço", kind: .number, format: currency),
                Column(name: "Total ()", kind: .number),
                Column(name: "Nota (uma explicação comprida)", kind: .number),
            ], [[.number(1), .number(1), .number(1), .number(1)]])
        #expect((0..<4).map { table.suggestedUnit(of: $0, locale: brazil) } == ["kg", "R$", nil, nil])
        #expect(table.suggestedUnit(of: 1, locale: Locale(identifier: "en_US@hours=h24")) == "R$")
    }

    @Test("Linha sem número fica fora e é contada, nunca vira zero; nomes repetidos continuam dois pontos")
    func points() {
        let table = table(
            [Column(name: "Mês"), Column(name: "Valor", kind: .number)],
            [
                [.text("Jan"), .number(5)], [.text("Fev"), .empty], [.text("Jan"), .number(-2)], [.empty, .number(1)],
                [.text("Mai"), .text("#DIV/0!")],
            ])
        let (points, omitted) = table.chartPoints(.init(kind: .bar, category: 0, values: [1]), locale: brazil)
        #expect(points.map(\.value) == [5, -2, 1] && points.map(\.label) == ["Jan", "Jan", "4"] && omitted == 2)
        #expect(Set(points.map(\.key)).count == 3)
    }

    @Test("Na linha do tempo os pontos vão na ordem das datas, e a linha sem data (um total) fica fora e é contada")
    func timeline() throws {
        let (january, march) = (
            try #require(TableText.date("2026-01-01", dayFirst: true)), try #require(TableText.date("2026-03-01", dayFirst: true))
        )
        let table = table(
            [Column(name: "Dia", kind: .date), Column(name: "Valor", kind: .number)],
            [[.date(march), .number(2)], [.date(january), .number(1)], [.text("Total"), .number(3)]])
        let line = table.chartPoints(.init(kind: .line, category: 0, values: [1]), locale: brazil)
        #expect(line.points.map(\.value) == [1, 2] && line.omitted == 1)
        #expect(table.chartPoints(.init(kind: .bar, category: 0, values: [1]), locale: brazil).points.map(\.value) == [2, 1, 3])
    }

    @Test("A pizza junta as menores numa fatia só, sem perder o total, e conta os valores que não mostra")
    func slices() {
        let points = [3, 10, -1, 9, 8, 1, 7, 2, 6, 0].enumerated().map {
            TableSnapshot.ChartPoint(id: $0.offset, label: "\($0.element)", date: nil, value: Double($0.element))
        }
        let result = TableSnapshot.slices(of: points, other: "Outros")
        #expect(result.slices.map(\.label) == ["10", "9", "8", "7", "6", "Outros"])
        #expect(result.slices.last?.value == 6 && result.grouped == 3 && result.omitted == 2 && result.total == 46)
        #expect(TableSnapshot.slices(of: Array(points.prefix(2)), other: "Outros").slices == Array(points.prefix(2)))
    }

    @Test("Pizza com valores muito grandes normaliza os pesos sem transbordar para infinito nem mostrar 0%")
    func slicesWithExtremeValuesPreservePercentages() {
        let pair = [
            TableSnapshot.ChartPoint(id: 0, label: "A", date: nil, value: 9e307),
            TableSnapshot.ChartPoint(id: 1, label: "B", date: nil, value: 9e307),
        ]
        let pairSlices = TableSnapshot.slices(of: pair, other: "Outros")
        #expect(pairSlices.slices.count == 2)
        #expect(pairSlices.totalWeight.isFinite)
        #expect(abs(pairSlices.share(at: 0) - 0.5) < 1e-12)
        #expect(abs(pairSlices.share(at: 1) - 0.5) < 1e-12)

        // Mais de 6 fatias gigantes agrupam em "Outros" com peso e fração finitos.
        let seven = (0..<7).map {
            TableSnapshot.ChartPoint(id: $0, label: "F\($0)", date: nil, value: 5e307)
        }
        let grouped = TableSnapshot.slices(of: seven, other: "Outros")
        #expect(grouped.slices.count == TableSnapshot.maximumSlices)
        #expect(grouped.grouped == 2)
        #expect(grouped.totalWeight.isFinite)
        #expect(grouped.slices.last?.value.isFinite == true)
        #expect(abs(grouped.share(at: 0) - (1.0 / 7.0)) < 1e-12)
        #expect(abs(grouped.share(at: 5) - (2.0 / 7.0)) < 1e-12)
    }

    @Test("Trocar para gráfico e voltar não muda os dados; gráfico fora das colunas é recusado")
    func switchingKeepsTheData() throws {
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        let original = table([Column(name: "Mês"), Column(name: "Valor", kind: .number)], [[.text("Jan"), .number(0.1)]])
        let item = try #require(model.addTable(TableImport(table: original), title: "T"))
        let chart = try #require(original.suggestedChart())
        #expect(model.setChart(chart, isShown: true, for: item.id))
        #expect(model.item(id: item.id)?.table?.showsChart == true && model.item(id: item.id)?.table?.rows == original.rows)
        #expect(!model.setChart(chart, isShown: true, for: item.id))
        // Fora do `#expect`: com `.init` dentro e `!` na frente, a macro do Xcode 27.3 lê o resultado ao contrário.
        let outside = TableSnapshot.Chart(kind: .bar, category: 7, values: [1])
        #expect(model.setChart(outside, isShown: true, for: item.id) == false)
        #expect(!model.setChart(nil, isShown: true, for: item.id))
        #expect(model.setChart(chart, isShown: false, for: item.id) && model.item(id: item.id)?.table?.chart == chart)
    }

    @Test("Tabela sem espaço para o gráfico: nada muda, e o aviso diz o motivo")
    func chartThatDoesNotFitWarns() throws {
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        let text = String(repeating: "a", count: 1_000)
        let full = table(
            [Column(name: "Mês"), Column(name: "Valor", kind: .number)], Array(repeating: [.text(text), .number(1)], count: 2_000)
        ).fitted().table
        let item = try #require(model.addTable(TableImport(table: full), title: "T"))
        let chart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1], title: String(repeating: "t", count: 1_000), unit: nil)
        #expect(!model.setChart(chart, isShown: true, for: item.id))
        #expect(model.lastError?.isEmpty == false && model.item(id: item.id)?.table == full)
    }

    @Test("Desfazer e refazer a troca do gráfico devolvem o desenho de antes")
    func undoingTheChart() throws {
        let model = BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
        let original = table([Column(name: "Mês"), Column(name: "Valor", kind: .number)], [[.text("Jan"), .number(0.1)]])
        let item = try #require(model.addTable(TableImport(table: original), title: "T"))
        let before = model.snapshot(itemIDs: [item.id])
        model.setChart(original.suggestedChart(), isShown: true, for: item.id)
        let change = try #require(model.edit(since: before))
        let redo = try #require(model.revert(change))
        #expect(model.item(id: item.id)?.table == original)
        _ = model.revert(redo)
        #expect(model.item(id: item.id)?.table?.shownChart?.kind == .bar)
    }
}
