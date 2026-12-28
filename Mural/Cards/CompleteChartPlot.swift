import Charts
import MuralKit
import NumberKit
import SwiftUI

/// O desenho do gráfico completo: um eixo de nomes, de datas ou de números, e as séries por cima da grade.
struct CompleteChartPlot: View {
    let table: TableSnapshot
    let chart: TableSnapshot.Chart
    let data: TableSnapshot.ChartData
    let readsPointer: Bool

    var body: some View {
        if chart.kind == .histogram {
            histogram
        } else if chart.kind == .scatter {
            framed(Chart { scatterMarks })
                .modifier(HorizontalScale(domain: data.horizontalDomain, isLogarithmic: chart.horizontalAxis?.isLogarithmic == true))
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: .automatic(desiredCount: 6)) { value in
                        AxisGridLine()
                        AxisValueLabel { Text(axisText(value.as(Double.self) ?? 0, column: chart.category)) }
                    }
                }
                .chartXAxisLabel(chart.category.map(table.columnName) ?? "", alignment: .trailing)
        } else if table.usesDates(chart) {
            framed(Chart { timelineMarks }).chartXScale(range: .plotDimension(padding: Self.edge))
        } else {
            framed(Chart { categoryMarks })
                .chartXScale(domain: data.categories.map(\.key))
                .chartXAxis {
                    let labels = Dictionary(uniqueKeysWithValues: data.categories.map { ($0.key, $0.label) })
                    AxisMarks(values: TableChart.spread(data.categories.map(\.key), over: 12)) { value in
                        AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4)) {
                            Text(value.as(String.self).flatMap { labels[$0] } ?? "").lineLimit(1)
                        }
                    }
                }
        }
    }

    /// Folga nas pontas do eixo X: sem ela, o primeiro e o último símbolo saem cortados ao meio e o último número não cabe.
    static let edge: CGFloat = 10

    // MARK: Marcas

    @ChartContentBuilder
    private var scatterMarks: some ChartContent {
        ForEach(Array(data.series.enumerated()), id: \.element.id) { index, series in
            RulePlot(series.points.filter { $0.high > $0.low }, x: .value("X", \.x), yStart: .value("−", \.low), yEnd: .value("+", \.high))
                .foregroundStyle(CompleteChart.colors[index].opacity(0.6))
            PointPlot(series.points, x: .value("X", \.x), y: .value("Y", \.value))
                .foregroundStyle(CompleteChart.colors[index])
                .symbol(CompleteChart.symbols[index])
                .symbolSize(36)
            if case .success(let trend) = series.trend, let low = series.points.map(\.x).min(), let high = series.points.map(\.x).max(),
                low < high
            {
                LinePlot(x: "X", y: "Y", domain: low...high) { trend.value(at: $0) }
                    .foregroundStyle(CompleteChart.colors[index])
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        overlayMarks
        referenceMark
    }

    /// As funções por cima dos pontos, no trecho de X que o gráfico mostra.
    @ChartContentBuilder
    private var overlayMarks: some ChartContent {
        let positions = data.series.flatMap { $0.points.map(\.x) }
        let range = data.horizontalDomain ?? (positions.min() ?? 0)...(positions.max() ?? 0)
        if let overlay = chart.overlay, range.lowerBound < range.upperBound {
            ForEach(overlay.expressions.indices, id: \.self) { index in
                if let function = overlay.function(overlay.expressions[index]) {
                    LinePlot(x: "X", y: "Y", domain: range, function: function)
                        // `Color`, e não `.primary`: numa marca, o estilo sozinho vira um tom do azul padrão do gráfico.
                        .foregroundStyle(Color.primary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
        }
    }

    @ChartContentBuilder
    private var timelineMarks: some ChartContent {
        ForEach(Array(data.series.enumerated()), id: \.element.id) { index, series in
            if chart.kind == .area {
                AreaPlot(
                    series.points, x: .value("X", \.day), y: .value("Y", \.value), series: .value("S", \.series), stacking: stacking
                )
                .foregroundStyle(CompleteChart.colors[index].opacity(areaOpacity))
            } else {
                RulePlot(
                    series.points.filter { $0.high > $0.low }, x: .value("X", \.day), yStart: .value("−", \.low), yEnd: .value("+", \.high)
                )
                .foregroundStyle(CompleteChart.colors[index].opacity(0.6))
                LinePlot(series.points, x: .value("X", \.day), y: .value("Y", \.value), series: .value("S", \.series))
                    .foregroundStyle(CompleteChart.colors[index])
            }
            if marksPoints(series) {
                PointPlot(series.points, x: .value("X", \.day), y: .value("Y", \.value))
                    .foregroundStyle(CompleteChart.colors[index])
                    .symbol(CompleteChart.symbols[index])
            }
        }
        referenceMark
    }

    @ChartContentBuilder
    private var categoryMarks: some ChartContent {
        ForEach(Array(data.series.enumerated()), id: \.element.id) { index, series in
            let errors = series.points.filter { $0.high > $0.low }
            switch chart.kind {
            case .bar where chart.stacking == nil:
                BarPlot(series.points, x: .value("X", \.key), y: .value("Y", \.value))
                    .position(by: .value("S", \.series))
                    .foregroundStyle(CompleteChart.colors[index])
                RulePlot(errors, x: .value("X", \.key), yStart: .value("−", \.low), yEnd: .value("+", \.high))
                    .position(by: .value("S", \.series))
                    .foregroundStyle(Color.primary)
            case .bar:
                BarPlot(series.points, x: .value("X", \.key), y: .value("Y", \.value), stacking: stacking)
                    .foregroundStyle(CompleteChart.colors[index])
            case .area:
                AreaPlot(
                    series.points, x: .value("X", \.key), y: .value("Y", \.value), series: .value("S", \.series), stacking: stacking
                )
                .foregroundStyle(CompleteChart.colors[index].opacity(areaOpacity))
            default:
                RulePlot(errors, x: .value("X", \.key), yStart: .value("−", \.low), yEnd: .value("+", \.high))
                    .foregroundStyle(CompleteChart.colors[index].opacity(0.6))
                LinePlot(series.points, x: .value("X", \.key), y: .value("Y", \.value), series: .value("S", \.series))
                    .foregroundStyle(CompleteChart.colors[index])
            }
            if marksPoints(series) {
                PointPlot(series.points, x: .value("X", \.key), y: .value("Y", \.value))
                    .foregroundStyle(CompleteChart.colors[index])
                    .symbol(CompleteChart.symbols[index])
            }
        }
        referenceMark
    }

    @ChartContentBuilder
    private var referenceMark: some ChartContent {
        if let reference = chart.reference {
            RuleMark(y: .value("Y", reference.value))
                .foregroundStyle(Color.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(
                    position: .top, alignment: .trailing, spacing: 2, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))
                ) {
                    Text(reference.label ?? reference.value.formatted()).foregroundStyle(.secondary).lineLimit(1)
                }
        }
    }

    private var stacking: MarkStackingMethod {
        // A porcentagem já vem calculada em cada ponto.
        chart.stacking == nil ? .unstacked : .standard
    }

    private var areaOpacity: Double { data.series.count > 1 && chart.stacking == nil ? 0.35 : 0.8 }

    /// O símbolo separa as linhas sem depender da cor; com muitos pontos só sujaria o traço. Um ponto sozinho não tem linha.
    private func marksPoints(_ series: TableSnapshot.ChartSeries) -> Bool {
        guard chart.kind == .line || chart.kind == .area && series.points.count == 1 else { return false }
        return series.points.count == 1 || data.series.count > 1 && series.points.count <= 24
    }

    private var histogram: some View {
        let edges = data.bins.map(\.lower) + data.bins.suffix(1).map(\.upper)
        return Chart {
            ForEach(data.bins) { bin in
                RectangleMark(
                    xStart: .value("X", bin.lower), xEnd: .value("X", bin.upper), yStart: .value("Y", 0), yEnd: .value("Y", bin.count)
                )
                .foregroundStyle(TableChart.color)
            }
            referenceMark
        }
        .chartXScale(domain: (edges.first ?? 0)...(edges.last ?? 1), range: .plotDimension(padding: Self.edge))
        .chartXAxis {
            AxisMarks(preset: .aligned, values: edges) { value in
                AxisTick()
                AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4)) {
                    Text(axisText(value.as(Double.self) ?? 0, column: chart.values.first))
                }
            }
        }
        .chartXAxisLabel(chart.values.first.map(table.columnName) ?? "", alignment: .trailing)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartYAxisLabel(
            String(localized: "Quantidade", comment: "Eixo do histograma: quantos valores há em cada faixa"), position: .topLeading
        )
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            if readsPointer {
                ChartPointerReader(proxy: proxy, showsColors: data.series.count > 1) { reading(at: $0, proxy: proxy) }
            }
        }
    }

    // MARK: Eixos

    private func framed(_ content: some View) -> some View {
        content
            .modifier(VerticalScale(domain: data.verticalDomain, isLogarithmic: chart.verticalAxis?.isLogarithmic == true))
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(axisText(value.as(Double.self) ?? 0, column: chart.values.first)) }
                }
            }
            .chartYAxisLabel(verticalName, position: .topLeading)
            .chartLegend(.hidden)
            // O que passa dos limites escolhidos não pode invadir os eixos.
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in
                if readsPointer {
                    ChartPointerReader(proxy: proxy, showsColors: data.series.count > 1) { reading(at: $0, proxy: proxy) }
                }
            }
    }

    /// Com várias séries, os nomes estão na legenda.
    private var verticalName: String { chart.unit ?? (data.series.count == 1 ? chart.values.first.map(table.columnName) ?? "" : "") }

    private func axisText(_ number: Double, column: Int?) -> String {
        let isShare = column == chart.values.first && chart.stacking == .percent
        if isShare || column.map({ table.columns[$0].format?.style == .percent }) == true {
            return number.formatted(.percent.precision(.fractionLength(0...1)))
        }
        // Anos e medidas pequenas perderiam o sentido como "2 mil" e "0".
        guard abs(number) >= 10_000 else { return number.formatted(.number.precision(.significantDigits(1...4)).grouping(.never)) }
        return number.formatted(.number.notation(.compactName))
    }
}

private struct VerticalScale: ViewModifier {
    let domain: ClosedRange<Double>?
    let isLogarithmic: Bool

    func body(content: Content) -> some View {
        if let domain {
            content.chartYScale(domain: domain, type: isLogarithmic ? .log : .linear)
        } else {
            content
        }
    }
}

private struct HorizontalScale: ViewModifier {
    let domain: ClosedRange<Double>?
    let isLogarithmic: Bool

    func body(content: Content) -> some View {
        if let domain {
            content.chartXScale(
                domain: domain, range: .plotDimension(padding: CompleteChartPlot.edge), type: isLogarithmic ? .log : .linear)
        } else {
            // Dez medidas entre 2010 e 2020 não podem virar um risco no fim de um eixo que sai do zero.
            content.chartXScale(domain: .automatic(includesZero: false), range: .plotDimension(padding: CompleteChartPlot.edge))
        }
    }
}

extension TableSnapshot.SeriesPoint {
    /// Só lido na linha do tempo, em que todo ponto tem data.
    var day: Date { date ?? .distantPast }
}
