import Foundation
import Testing

@testable import MuralKit

@Suite("Dados do gráfico completo")
struct ChartSeriesTests {
    private static let locale = Locale(identifier: "pt_BR")

    private func table(_ rows: [[TableSnapshot.Value]]) -> TableSnapshot {
        let columns = rows[0].indices.map { column in
            TableSnapshot.Column(name: "C\(column)", kind: rows.contains { $0[column].number != nil } ? .number : .text)
        }
        return TableSnapshot(columns: columns, rows: rows)
    }

    @Test("Cada coluna vira uma série; a linha sem um dos números continua com os outros e é contada")
    func severalSeries() {
        let table = table([
            [.text("A"), .number(1), .number(10)], [.text("B"), .empty, .number(20)], [.text("C"), .number(3), .number(-5)],
        ])
        let data = table.chartData(.init(kind: .bar, category: 0, values: [1, 2]), locale: Self.locale)
        #expect(data.series.map(\.id) == [1, 2])
        #expect(data.series.map { $0.points.map(\.value) } == [[1, 3], [10, 20, -5]])
        #expect(data.categories.map(\.label) == ["A", "B", "C"] && data.omittedRows == 1)
        #expect(data.verticalDomain == nil && data.outside == 0)
    }

    @Test("A ordem das barras é a do total da linha; empate fica na ordem da tabela")
    func order() {
        let table = table([
            [.text("A"), .number(5), .number(5)], [.text("B"), .number(1), .number(1)], [.text("C"), .number(8), .number(2)],
        ])
        var chart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1, 2])
        chart.order = .descending
        #expect(table.chartData(chart, locale: Self.locale).categories.map(\.label) == ["A", "C", "B"])
        chart.order = .ascending
        #expect(table.chartData(chart, locale: Self.locale).categories.map(\.label) == ["B", "A", "C"])
    }

    @Test("Porcentagem empilhada soma 1 em cada linha; negativo não entra e é contado")
    func percent() {
        let table = table([
            [.text("A"), .number(1), .number(3)], [.text("B"), .number(-2), .number(4)], [.text("C"), .number(0), .number(0)],
        ])
        var chart = TableSnapshot.Chart(kind: .bar, category: 0, values: [1, 2])
        chart.stacking = .percent
        let data = table.chartData(chart, locale: Self.locale)
        #expect(data.series.map { $0.points.map(\.value) } == [[0.25], [0.75, 1]])
        #expect(data.omittedValues == 1)

        // Valores extremos (1e308) cuja soma direta transbordaria não viram 0% (A7).
        let huge = self.table([[.number(1e308), .number(1e308)]])
        var hugeChart = TableSnapshot.Chart(kind: .bar, category: nil, values: [0, 1])
        hugeChart.stacking = .percent
        let hugeData = huge.chartData(hugeChart, locale: Self.locale)
        #expect(hugeData.series.map { $0.points.map(\.value) } == [[0.5], [0.5]])
    }

    @Test("Escala logarítmica tira zero e negativo, vai de potência a potência de 10 e nunca desce a margem de erro até o zero")
    func logarithm() {
        let table = table([
            [.number(1), .number(5), .number(9)], [.number(2), .number(0), .number(1)], [.number(3), .number(400), .number(1)],
        ])
        var chart = TableSnapshot.Chart(kind: .scatter, category: 0, values: [1])
        chart.verticalAxis = .init(isLogarithmic: true)
        chart.errors = [1: 2]
        let data = table.chartData(chart, locale: Self.locale)
        #expect(data.series[0].points.map(\.value) == [5, 400] && data.omittedValues == 1)
        #expect(data.series[0].points.map(\.low) == [5, 399] && data.series[0].points.map(\.high) == [14, 401])
        #expect(data.verticalDomain == 1...1_000)
        // Limites que esta escala não tem, como a pessoa os digita antes de o editor recusar.
        for (minimum, maximum) in [(-5.0, -10.0), (0, 0), (-1, 100), (1e308, nil), (nil, -1)] as [(Double?, Double?)] {
            chart.verticalAxis = .init(minimum: minimum, maximum: maximum, isLogarithmic: true)
            #expect((table.chartData(chart, locale: Self.locale).verticalDomain?.lowerBound ?? 1) > 0)
        }
    }

    @Test("Limites escolhidos valem e o que ficou fora é contado; a barra continua a sair do zero")
    func limits() {
        let table = table([[.number(1), .number(10)], [.number(2), .number(20)], [.number(3), .number(90)]])
        var chart = TableSnapshot.Chart(kind: .scatter, category: 0, values: [1])
        chart.verticalAxis = .init(minimum: 5, maximum: 50)
        chart.horizontalAxis = .init(minimum: 2)
        var data = table.chartData(chart, locale: Self.locale)
        #expect(data.verticalDomain == 5...50 && data.horizontalDomain?.lowerBound == 2 && data.outside == 2)
        // Um limite só, além de todos os dados.
        chart.verticalAxis = .init(minimum: 500)
        #expect(table.chartData(chart, locale: Self.locale).verticalDomain?.lowerBound == 500)
        chart.verticalAxis = .init(maximum: -500)
        #expect(table.chartData(chart, locale: Self.locale).verticalDomain?.upperBound == -500)
        chart.kind = .bar
        chart.verticalAxis = .init(minimum: 5, maximum: 50)
        data = table.chartData(chart, locale: Self.locale)
        #expect(data.verticalDomain == 0...50 && data.outside == 1)
    }

    @Test("Histograma: faixas redondas que contam cada valor uma vez")
    func histogram() {
        let numbers = [1, 2, 2, 3, 7, 10].map(Double.init)
        let bins = TableSnapshot.bins(of: numbers)
        #expect(bins.map(\.count).reduce(0, +) == numbers.count)
        #expect(bins.first?.lower == 0 && bins.last?.upper == 10 && bins.last?.count == 1)
        for bin in bins.dropLast() { #expect(bin.count == numbers.count { $0 >= bin.lower && $0 < bin.upper }) }
        #expect(TableSnapshot.bins(of: []).isEmpty)
        #expect(TableSnapshot.bins(of: [4, 4, 4]).map(\.count) == [3])
        // `3 × 0,1` não é 0,3 na conta do computador: os três 0,3 ficavam na faixa de baixo.
        let tenths = TableSnapshot.bins(of: [0.1, 0.2, 0.3, 0.3, 0.3, 0.4, 0.5, 0.5])
        #expect(tenths.map(\.lower) == [0.1, 0.2, 0.3, 0.4] && tenths.map(\.count) == [1, 1, 3, 3])
        #expect(TableSnapshot.bins(of: [0.3, 0.4, 0.5, 0.6, 0.6, 0.7]).map(\.lower).first == 0.3)
        // Extremos que um mural de fora pode trazer: não travam, não criam faixas sem fim nem limites infinitos (A7).
        for hostile: [Double] in [
            [-1e308, 1e308], [1e16, 1e16 + 2], [0, 5e-324], [-1e-300, 1e300], [1e308, 1e308],
            [Double.greatestFiniteMagnitude], [-Double.greatestFiniteMagnitude], [0, Double.greatestFiniteMagnitude],
        ] {
            let bins = TableSnapshot.bins(of: hostile)
            #expect((1...100).contains(bins.count) && bins.map(\.count).reduce(0, +) == hostile.count, "\(hostile)")
            for bin in bins {
                #expect(bin.lower.isFinite && bin.upper.isFinite && bin.lower < bin.upper, "\(hostile) -> \(bin)")
            }
        }
    }

    @Test("Tendência só na dispersão, com o motivo quando não dá")
    func trend() throws {
        let table = table([[.number(1), .number(3)], [.number(2), .number(5)], [.number(3), .number(7)]])
        var chart = TableSnapshot.Chart(kind: .scatter, category: 0, values: [1])
        chart.trend = .linear
        #expect(try table.chartData(chart).series[0].trend?.get().equation(locale: Self.locale) == "y = 2·x + 1")
        chart.trend = .cubic
        #expect(table.chartData(chart).series[0].trend == .failure(.tooFewPoints(needed: 4)))
        chart.kind = .bar
        #expect(table.chartData(chart).series[0].trend == nil)
    }

    @Test("Linha e área sobre datas seguem o tempo; sem data, a linha da tabela fica fora")
    func timeline() {
        let day = Date(timeIntervalSince1970: 0)
        var table = table([[.date(day + 86_400), .number(2)], [.date(day), .number(1)], [.text("?"), .number(9)]])
        table.columns[0].kind = .date
        let data = table.chartData(.init(kind: .area, category: 0, values: [1]))
        #expect(data.series[0].points.map(\.value) == [1, 2] && data.omittedRows == 1)
    }

    @Test("Mais colunas que o máximo de séries: o resto é contado")
    func manyColumns() {
        let table = table([(0..<9).map { .number(Double($0)) }])
        let data = table.chartData(.init(kind: .line, category: nil, values: Array(0..<9)))
        #expect(data.series.count == TableSnapshot.Chart.maximumSeries && data.omittedColumns == 3)
        // A parte de cada uma continua a ser sobre a linha inteira: 1 em 36, e não 1 em 15.
        var chart = TableSnapshot.Chart(kind: .bar, category: nil, values: Array(0..<9))
        chart.stacking = .percent
        #expect(table.chartData(chart).series[1].points[0].value == 1.0 / 36)
    }

    @Test("Voltar para barras simples devolve o gráfico de sempre, no formato que as versões antigas abrem")
    func cleaning() {
        var chart = TableSnapshot.Chart(kind: .scatter, category: 0, values: [1])
        chart.trend = .linear
        chart.horizontalAxis = .init(minimum: 1)
        chart.verticalAxis = .init(isLogarithmic: true)
        chart.errors = [1: 2, 7: 3]
        #expect(chart.cleaned().errors == [1: 2] && chart.cleaned().trend == .linear)
        chart.errors = nil
        chart.stacking = .total
        chart.kind = .bar
        #expect(chart.cleaned() == TableSnapshot.Chart(kind: .bar, category: 0, values: [1]) && !chart.cleaned().isExtended)
        chart.values = [1, 2]
        chart.errors = [1: 3]
        #expect(chart.cleaned().stacking == .total && chart.cleaned().errors == nil)
        chart.kind = .pie
        #expect(chart.cleaned().values == [1])
    }
}
