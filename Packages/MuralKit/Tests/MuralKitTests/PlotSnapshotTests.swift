import Foundation
import Testing

@testable import MuralKit

/// O cartão de função e as opções novas do gráfico no domínio: controles, ida e volta sem mudar valores, limites e o formato 25.
@MainActor
@Suite("Função e gráfico completo: modelo e formato")
struct PlotSnapshotTests {
    private typealias Chart = TableSnapshot.Chart
    private typealias Interval = PlotSnapshot.Interval

    private static func wave() -> PlotSnapshot {
        var plot = PlotSnapshot(expressions: ["a*sin(b*x)", "1/x"], vertical: Interval(minimum: -2, maximum: 2))
        plot.setValue(0.1, of: "a")
        return plot
    }

    private static func item(_ plot: PlotSnapshot) -> BoardItem { BoardItem(kind: .plot, title: "Onda", plot: plot) }

    private static func table(_ chart: Chart?) -> BoardItem {
        BoardItem(
            kind: .table, title: "Medidas",
            table: TableSnapshot(
                columns: [.init(name: "x", kind: .number), .init(name: "y", kind: .number), .init(name: "erro", kind: .number)],
                rows: [[.number(0.1), .number(1), .number(0.2)]], chart: chart, showsChart: chart != nil))
    }

    /// Um gráfico com todas as opções do formato 25.
    private static func complete() -> Chart {
        var chart = Chart(kind: .scatter, category: 0, values: [1, 2], title: "T", unit: "m")
        chart.stacking = .percent
        chart.order = .descending
        chart.trend = .exponential
        chart.errors = [1: 2]
        chart.reference = .init(value: 9.81, label: "g")
        chart.horizontalAxis = .init(minimum: 0.1, isLogarithmic: true)
        chart.verticalAxis = .init(minimum: -1, maximum: 1.5)
        chart.overlay = wave()
        return chart
    }

    private static func model() -> BoardModel {
        BoardModel(
            board: Board(), store: BoardStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            persistence: .deferred)
    }

    @Test("Cada nome usado nas contas ganha um controle; o que já existia guarda o valor, e o que sobrou sai")
    func controlsFollowTheExpressions() {
        var plot = Self.wave()
        #expect(plot.controls.map(\.name) == ["a", "b"] && plot.controls.map(\.value) == [0.1, 1])
        plot.expressions = ["c*x + a"]
        plot.updateControls()
        #expect(plot.controls.map(\.name) == ["c", "a"] && plot.controls.map(\.value) == [1, 0.1])
    }

    @Test("No meio da digitação, com a conta ilegível, nenhum controle perde o valor")
    func typingKeepsTheControls() {
        var plot = Self.wave()
        plot.expressions[0] = "a*sin(b*"
        plot.updateControls()
        #expect(plot.controls.map(\.name) == ["a", "b"] && plot.controls.first?.value == 0.1)
        #expect(plot.isValid && plot.function(plot.expressions[0]) == nil)
    }

    @Test("A função usa os valores dos controles; além do limite de controles não há curva, em vez de uma vazia")
    func functionUsesTheControls() throws {
        var plot = PlotSnapshot(expressions: ["a*x^2 + b", "a", "t"])
        plot.setValue(3, of: "a")
        plot.setValue(99, of: "b")
        #expect(plot.controls[1].value == 5, "o valor fica dentro da faixa")
        let curve = try #require(plot.function("a*x^2 + b"))
        let constant = try #require(plot.function("a"))
        #expect(curve(2) == 17 && constant(100) == 3)
        #expect(plot.function("z*x") == nil)
        plot.setRange(Interval(minimum: 0, maximum: 1), of: "a")
        #expect(plot.controls[0].value == 1)
        plot.setRange(Interval(minimum: 1, maximum: 1), of: "a")
        plot.setValue(.nan, of: "a")
        #expect(plot.controls[0].range == Interval(minimum: 0, maximum: 1) && plot.controls[0].value == 1)

        let names = "abcdfghjklmnopqrs".map(String.init)
        let crowded = PlotSnapshot(expressions: [names.joined(separator: "+")])
        #expect(crowded.controls.count == PlotSnapshot.maximumControls && crowded.isValid)
        #expect(crowded.function(crowded.expressions[0]) == nil)
    }

    @Test("Vão e voltam pelo arquivo do mural sem mudar um valor")
    func roundTrip() throws {
        for item in [Self.item(Self.wave()), Self.table(Self.complete())] {
            let decoded = try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(item))
            #expect(decoded == item && decoded.plot == item.plot && decoded.table?.chart == item.table?.chart)
        }
    }

    @Test("O cartão de função e cada opção nova pedem o formato 25; o gráfico simples continua no 24, com os mesmos bytes")
    func formatVersion() throws {
        #expect(Board.plotsFormatVersion == 25 && Board.currentFormatVersion == 25)
        #expect(Board(items: [Self.item(Self.wave())]).syncFormatVersion == 25)
        let simple = Chart(kind: .bar, category: 0, values: [1], title: "T", unit: "m")
        #expect(Board(items: [Self.table(nil)]).formatVersion == 24 && Board(items: [Self.table(simple)]).formatVersion == 24)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(
            String(decoding: try encoder.encode(simple), as: UTF8.self)
                == #"{"category":0,"kind":"bar","title":"T","unit":"m","values":[1]}"#)

        let options: [(inout Chart) -> Void] = [
            { $0.kind = .scatter }, { $0.kind = .area }, { $0.kind = .histogram }, { $0.values = [1, 2] }, { $0.stacking = .total },
            { $0.order = .ascending }, { $0.trend = .linear }, { $0.errors = [1: 2] }, { $0.reference = .init(value: 1) },
            { $0.horizontalAxis = .init() }, { $0.verticalAxis = .init(isLogarithmic: true) },
            { $0.overlay = PlotSnapshot(expressions: ["x"]) },
        ]
        for (index, option) in options.enumerated() {
            var chart = simple
            option(&chart)
            #expect(Board(items: [Self.table(chart)]).formatVersion == 25, "opção \(index)")
        }
    }

    @Test("O que chega de fora além dos limites é recusado: contas, controles, faixas e números impossíveis")
    func limits() {
        #expect(Self.wave().isValid)
        let huge = Interval(minimum: -.greatestFiniteMagnitude, maximum: .greatestFiniteMagnitude)
        let refused = [
            PlotSnapshot(expressions: []), PlotSnapshot(expressions: Array(repeating: "x", count: 7)),
            PlotSnapshot(expressions: [String(repeating: "x", count: 1_001)]),
            PlotSnapshot(expressions: ["x"], horizontal: Interval(minimum: 1, maximum: 1)),
            PlotSnapshot(expressions: ["x"], horizontal: huge),
            PlotSnapshot(expressions: ["x"], vertical: Interval(minimum: .nan, maximum: 1)),
            PlotSnapshot(expressions: ["a"], controls: [.init(name: "a", value: 9)]),
            PlotSnapshot(expressions: ["a"], controls: [.init(name: "a", value: .nan)]),
        ]
        for (index, plot) in refused.enumerated() { #expect(!plot.isValid, "função \(index)") }

        #expect(Self.complete().isValid)
        let changes: [(inout Chart) -> Void] = [
            { $0.reference = .init(value: .infinity) }, { $0.reference = .init(value: 1, label: String(repeating: "g", count: 101)) },
            { $0.horizontalAxis = .init(minimum: 0, isLogarithmic: true) }, { $0.verticalAxis = .init(minimum: 2, maximum: 1) },
            { $0.verticalAxis = .init(maximum: .nan) }, { $0.overlay = PlotSnapshot(expressions: []) },
        ]
        for (index, change) in changes.enumerated() {
            var chart = Self.complete()
            change(&chart)
            #expect(!chart.isValid && Self.table(chart).table?.isValid == false, "gráfico \(index)")
        }
        var outside = Self.complete()
        outside.errors = [1: 9]
        #expect(!outside.fits(columnCount: 3) && Self.complete().fits(columnCount: 3))
        let repeated = Chart(kind: .bar, category: 0, values: [1, 1])
        #expect(!repeated.fits(columnCount: 3))
    }

    @Test("Uma opção nova ilegível tira só o gráfico, nunca os dados da tabela")
    func toleratesUnknownOptions() throws {
        let json = #"""
            {"columns":[{"name":"A","kind":"number"}],"rows":[[2]],"chart":{"kind":"bar","values":[0],"trend":"mágica"},"showsChart":true}
            """#
        let table = try JSONDecoder().decode(TableSnapshot.self, from: Data(json.utf8))
        #expect(table.rows == [[.number(2)]] && table.chart == nil)
    }

    @Test("O pacote aceita a função válida e recusa a que passa do limite, a sem dados e a guardada em outro tipo")
    func packageValidation() async throws {
        let items = FileManager.default.temporaryDirectory.appendingPathComponent("MuralFuncao-\(UUID().uuidString)/Items")
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: items.deletingLastPathComponent()) }
        let service = BoardPortablePackageService()
        try await service.validateBoard(Board(items: [Self.item(Self.wave()), Self.table(Self.complete())]), itemsURL: items)
        for item in [
            Self.item(PlotSnapshot(expressions: [])), BoardItem(kind: .plot, title: "Sem dados"),
            BoardItem(kind: .text, title: "Nota", plot: Self.wave()),
        ] {
            await #expect(throws: BoardPortablePackageError.invalidPlot(item.id)) {
                try await service.validateBoard(Board(items: [item]), itemsURL: items)
            }
        }
    }

    @Test("Criar, mudar um controle, desfazer e refazer; o que não vale não muda nada")
    func modelAndUndo() throws {
        let model = Self.model()
        #expect(model.addPlot(PlotSnapshot(expressions: []), title: "T") == nil && model.board.items.isEmpty)
        let original = Self.wave()
        let item = try #require(model.addPlot(original, title: "Onda"))
        let before = model.snapshot(itemIDs: [item.id])
        var changed = original
        changed.setValue(2, of: "a")
        #expect(model.setPlot(changed, for: item.id))
        #expect(!model.setPlot(changed, for: item.id))
        #expect(!model.setPlot(PlotSnapshot(expressions: []), for: item.id))
        let change = try #require(model.edit(since: before))
        let redo = try #require(model.revert(change))
        #expect(model.item(id: item.id)?.plot == original)
        _ = model.revert(redo)
        #expect(model.item(id: item.id)?.plot == changed)
    }
}
