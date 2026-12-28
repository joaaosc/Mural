import Accessibility
import Charts
import MuralKit
import SwiftUI

/// O gráfico de uma tabela, no cartão, no editor e na página: barras desde o zero, linha no tempo ou na ordem da tabela, ou pizza com
/// até seis fatias e legenda. O que não entra no desenho é dito embaixo.
struct TableChart: View {
    let table: TableSnapshot
    let chart: TableSnapshot.Chart
    let font: Font
    let readsPointer: Bool
    private let points: [TableSnapshot.ChartPoint]
    private let omitted: Int

    init(table: TableSnapshot, chart: TableSnapshot.Chart, font: Font = CardType.caption, readsPointer: Bool = false) {
        self.table = table
        self.chart = chart
        self.font = font
        self.readsPointer = readsPointer
        (points, omitted) = chart.isExtended ? ([], 0) : table.chartPoints(chart)
    }

    var body: some View {
        if chart.isExtended {
            CompleteChart(table: table, chart: chart, readsPointer: readsPointer).font(font)
        } else {
            simple
        }
    }

    private var simple: some View {
        VStack(alignment: .leading, spacing: 6) {
            if points.isEmpty || (chart.kind == .pie && slices.slices.isEmpty) {
                Text("Nada para desenhar")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if chart.kind == .pie {
                TablePie(slices: slices, unit: chart.unit)
            } else {
                // As datas da tabela são dias de um calendário fixo: no fuso do Mac, a meia-noite cairia na véspera.
                axes
                    .environment(\.calendar, TableSnapshot.calendar)
                    .environment(\.timeZone, TableSnapshot.calendar.timeZone)
            }
            if let note = Self.note(omitted: omitted, isTimeline: table.usesTimeAxis(chart), slices: chart.kind == .pie ? slices : nil) {
                Text(note)
                    .foregroundStyle(Theme.cardMetadata)
                    .lineLimit(2)
            }
        }
        .font(font)
    }

    private var slices: TableSnapshot.Slices { Self.slices(of: points) }

    fileprivate static func slices(of points: [TableSnapshot.ChartPoint]) -> TableSnapshot.Slices {
        TableSnapshot.slices(
            of: points, other: String(localized: "Outros", comment: "Nome da fatia que soma as menores de um gráfico de pizza"))
    }

    // MARK: Barras e linha

    @ViewBuilder
    private var axes: some View {
        if table.usesTimeAxis(chart) {
            framed(
                Chart {
                    LinePlot(points, x: .value(categoryName, \.day), y: .value(valueName, \.value))
                        .foregroundStyle(Self.color)
                    if points.count == 1 { PointPlot(points, x: .value(categoryName, \.day), y: .value(valueName, \.value)) }
                })
        } else {
            framed(
                Chart {
                    if chart.kind == .line {
                        LinePlot(points, x: .value(categoryName, \.key), y: .value(valueName, \.value))
                            .foregroundStyle(Self.color)
                        if points.count == 1 { PointPlot(points, x: .value(categoryName, \.key), y: .value(valueName, \.value)) }
                    } else {
                        BarPlot(points, x: .value(categoryName, \.key), y: .value(valueName, \.value))
                            .foregroundStyle(Self.color)
                    }
                }
                .chartXAxis {
                    let labels = Dictionary(uniqueKeysWithValues: points.map { ($0.key, $0.label) })
                    AxisMarks(values: Self.spread(points.map(\.key), over: 12)) { value in
                        AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4)) {
                            Text(value.as(String.self).flatMap { labels[$0] } ?? "").lineLimit(1)
                        }
                    }
                })
        }
    }

    private func framed(_ content: some View) -> some View {
        content
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(axisText(value.as(Double.self) ?? 0)) }
                }
            }
            .chartYAxisLabel(chart.unit ?? valueName, position: .topLeading)
            .chartLegend(.hidden)
    }

    /// Uma série, uma cor; o texto fica na cor do texto.
    static let color = Color.blue

    private var categoryName: String { chart.category.map(table.columnName) ?? "" }
    private var valueName: String { chart.values.first.map(table.columnName) ?? "" }

    private func axisText(_ number: Double) -> String {
        if let column = chart.values.first, table.columns[column].format?.style == .percent {
            return number.formatted(.percent.precision(.fractionLength(0...1)))
        }
        return number.formatted(.number.notation(.compactName))
    }

    /// Até `count` itens espalhados por igual: duas mil etiquetas no eixo só custariam tempo, porque não caberiam.
    static func spread(_ keys: [String], over count: Int) -> [String] {
        let step = max(1, Int((Double(keys.count) / Double(count)).rounded(.up)))
        return stride(from: 0, to: keys.count, by: step).map { keys[$0] }
    }

    // MARK: Texto

    /// O que o desenho não mostra: linhas sem número, valores que uma pizza não tem como mostrar e as fatias somadas em "Outros".
    static func note(omitted: Int, isTimeline: Bool, slices: TableSnapshot.Slices?) -> String? {
        var parts: [String] = []
        if omitted > 0, isTimeline {
            parts.append(
                String(
                    localized: "\(omitted) linhas sem número ou data",
                    comment: "Nota do gráfico de linha no tempo: linhas que ficaram fora dele"))
        } else if omitted > 0 {
            parts.append(
                String(localized: "\(omitted) linhas sem número", comment: "Nota do gráfico: linhas da tabela que ficaram fora dele"))
        }
        if let slices, slices.omitted > 0 {
            parts.append(
                String(
                    localized: "\(slices.omitted) valores zero ou negativos",
                    comment: "Nota do gráfico de pizza: valores que ele não mostra"))
        }
        if let slices, slices.grouped > 0 {
            parts.append(
                String(
                    localized: "Outros soma \(slices.grouped) fatias", comment: "Nota do gráfico de pizza: a última fatia junta as menores")
            )
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// O gráfico em palavras, para quem o ouve: o tipo, quantos pontos, o maior e o menor.
    static func spokenParts(of table: TableSnapshot, _ chart: TableSnapshot.Chart) -> [String] {
        if chart.isExtended { return CompleteChart.spokenParts(of: table, chart) }
        let read = table.chartPoints(chart)
        let slices = chart.kind == .pie ? slices(of: read.points) : nil
        let points = slices?.slices ?? read.points
        var parts = [chart.kind.spokenName, String(localized: "\(points.count) valores", comment: "Quantos valores um gráfico mostra")]
        if let column = chart.values.first, let highest = points.max(by: { $0.value < $1.value }),
            let lowest = points.min(by: { $0.value < $1.value })
        {
            let format = table.columns[column].format
            parts.append(
                String(
                    localized: "maior: \(highest.label), \(TableSnapshot.text(.number(highest.value), format: format))",
                    comment: "Fala do gráfico: o nome e o valor do maior ponto"))
            parts.append(
                String(
                    localized: "menor: \(lowest.label), \(TableSnapshot.text(.number(lowest.value), format: format))",
                    comment: "Fala do gráfico: o nome e o valor do menor ponto"))
        }
        return parts + [note(omitted: read.omitted, isTimeline: table.usesTimeAxis(chart), slices: slices)].compactMap(\.self)
    }
}

/// Pizza com a legenda ao lado: nome e parte de cada fatia, na ordem delas, para a cor não ser a única pista.
private struct TablePie: View {
    let slices: TableSnapshot.Slices
    let unit: String?

    private static let colors: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]

    var body: some View {
        HStack(spacing: 12) {
            Chart(Array(slices.slices.enumerated()), id: \.element.id) { index, slice in
                SectorMark(angle: .value(slice.label, slices.weight(at: index)), angularInset: 1)
                    .foregroundStyle(color(of: slice))
            }
            .chartLegend(.hidden)
            VStack(alignment: .leading, spacing: 3) {
                if let unit { Text(unit).foregroundStyle(Theme.cardMetadata) }
                ForEach(Array(slices.slices.enumerated()), id: \.element.id) { index, slice in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(color(of: slice)).frame(width: 9, height: 9)
                        Text(slice.label).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(slices.share(at: index), format: .percent.precision(.fractionLength(0...1)))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
            .frame(maxWidth: 200)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func color(of slice: TableSnapshot.ChartPoint) -> Color {
        if slice.id < 0 { return .gray }
        return Self.colors[(slices.slices.firstIndex { $0.id == slice.id } ?? 0) % Self.colors.count]
    }
}

/// O gráfico para o VoiceOver explorar ponto a ponto e ouvir como som, com os nomes da tabela no lugar das posições do eixo.
struct TableChartDescriptor: AXChartDescriptorRepresentable {
    let title: String
    let table: TableSnapshot
    let chart: TableSnapshot.Chart

    func makeChartDescriptor() -> AXChartDescriptor {
        if chart.isExtended { return makeCompleteDescriptor() }
        let read = table.chartPoints(chart).points
        let points = chart.kind == .pie ? TableChart.slices(of: read).slices : read
        let format = chart.values.first.flatMap { table.columns[$0].format }
        let values = points.map(\.value)
        let labels = points.enumerated().map { "\($0.offset + 1). \($0.element.label)" }
        return AXChartDescriptor(
            title: title, summary: TableChart.spokenParts(of: table, chart).joined(separator: ", "),
            xAxis: AXCategoricalDataAxisDescriptor(title: chart.category.map(table.columnName) ?? "", categoryOrder: labels),
            yAxis: AXNumericDataAxisDescriptor(
                title: chart.unit ?? chart.values.first.map(table.columnName) ?? "",
                range: min(0, values.min() ?? 0)...max(0, values.max() ?? 0), gridlinePositions: []
            ) { TableSnapshot.text(.number($0), format: format) },
            additionalAxes: [],
            series: [
                AXDataSeriesDescriptor(
                    name: chart.values.first.map(table.columnName) ?? "", isContinuous: chart.kind == .line,
                    dataPoints: zip(labels, values).map { AXDataPoint(x: $0, y: $1) })
            ])
    }
}

extension TableChartDescriptor {
    private func makeCompleteDescriptor() -> AXChartDescriptor {
        let data = table.chartData(chart)
        let isScatter = chart.kind == .scatter
        let bins = Dictionary(uniqueKeysWithValues: data.bins.enumerated().map { ($0.offset, CompleteChart.binText($0.element)) })
        let labels = Dictionary(
            uniqueKeysWithValues: data.categories.enumerated().map { ($0.element.id, "\($0.offset + 1). \($0.element.label)") })
        let format = chart.stacking == .percent ? .init(style: .percent) : chart.values.first.flatMap { table.columns[$0].format }
        var series = data.series.map { series in
            AXDataSeriesDescriptor(
                name: table.columnName(series.id), isContinuous: chart.kind == .line || chart.kind == .area,
                dataPoints: series.points.map { point in
                    isScatter ? AXDataPoint(x: point.x, y: point.value) : AXDataPoint(x: labels[point.id] ?? point.label, y: point.value)
                })
        }
        if !bins.isEmpty {
            series = [
                AXDataSeriesDescriptor(
                    name: chart.values.first.map(table.columnName) ?? "", isContinuous: false,
                    dataPoints: data.bins.enumerated().map { AXDataPoint(x: bins[$0.offset] ?? "", y: Double($0.element.count)) })
            ]
        }
        let values = data.bins.map { Double($0.count) } + data.series.flatMap { $0.points.map(\.value) }
        let horizontal = data.series.flatMap { $0.points.map(\.x) }
        let xAxis: any AXDataAxisDescriptor =
            isScatter
            ? AXNumericDataAxisDescriptor(
                title: chart.category.map(table.columnName) ?? "", range: (horizontal.min() ?? 0)...(horizontal.max() ?? 0),
                gridlinePositions: []
            ) { TableSnapshot.text(.number($0), format: chart.category.flatMap { table.columns[$0].format }) }
            : AXCategoricalDataAxisDescriptor(
                title: chart.category.map(table.columnName) ?? "",
                categoryOrder: bins.isEmpty ? data.categories.compactMap { labels[$0.id] } : bins.sorted { $0.key < $1.key }.map(\.value))
        return AXChartDescriptor(
            title: title, summary: TableChart.spokenParts(of: table, chart).joined(separator: ", "), xAxis: xAxis,
            yAxis: AXNumericDataAxisDescriptor(
                title: chart.unit ?? "", range: min(0, values.min() ?? 0)...max(0, values.max() ?? 0), gridlinePositions: []
            ) { TableSnapshot.text(.number($0), format: bins.isEmpty ? format : nil) },
            additionalAxes: [], series: series)
    }
}

extension TableSnapshot.ChartPoint {
    /// Só lido na linha do tempo, em que todo ponto tem data.
    fileprivate var day: Date { date ?? .distantPast }
}

extension TableSnapshot.Chart.Kind {
    /// Os tipos do editor simples.
    static let basic: [Self] = [.bar, .line, .pie]

    var title: LocalizedStringKey {
        switch self {
        case .bar: "Barras"
        case .line: "Linha"
        case .pie: "Pizza"
        case .scatter: "Dispersão"
        case .area: "Área"
        case .histogram: "Histograma"
        }
    }

    var spokenName: String {
        switch self {
        case .bar: String(localized: "Gráfico de barras")
        case .line: String(localized: "Gráfico de linha")
        case .pie: String(localized: "Gráfico de pizza")
        case .scatter: String(localized: "Gráfico de dispersão")
        case .area: String(localized: "Gráfico de área")
        case .histogram: String(localized: "Histograma")
        }
    }
}

#if DEBUG
#Preview("Barras", traits: .fixedLayout(width: 320, height: 280)) {
    TableChart(table: .preview, chart: .init(kind: .bar, category: 0, values: [1], unit: "R$")).padding(20)
}

#Preview("Linha", traits: .fixedLayout(width: 320, height: 280)) {
    TableChart(table: .preview, chart: .init(kind: .line, category: 0, values: [2])).padding(20)
}

#Preview("Pizza", traits: .fixedLayout(width: 320, height: 280)) {
    TableChart(table: .preview, chart: .init(kind: .pie, category: 0, values: [1], unit: "R$")).padding(20)
}
#endif
