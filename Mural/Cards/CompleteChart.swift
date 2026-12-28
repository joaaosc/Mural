import Charts
import MuralKit
import NumberKit
import SwiftUI

/// O gráfico com mais de uma série, dispersão, área, histograma, margem de erro, tendência ou eixos escolhidos. O simples continua em
/// `TableChart`. Guarda só a tabela e as escolhas: os pontos são refeitos quando elas mudam, e não a cada passagem do cartão.
struct CompleteChart: View {
    let table: TableSnapshot
    let chart: TableSnapshot.Chart
    /// Se mostra o valor sob o ponteiro. No cartão do mural o ponteiro move e seleciona o próprio cartão.
    var readsPointer = false

    var body: some View {
        let data = table.chartData(chart)
        VStack(alignment: .leading, spacing: 6) {
            if data.isEmpty {
                Text("Nada para desenhar")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CompleteChartPlot(table: table, chart: chart.cleaned(), data: data, readsPointer: readsPointer)
                    // As datas da tabela são dias de um calendário fixo: no fuso do Mac, a meia-noite cairia na véspera.
                    .environment(\.calendar, TableSnapshot.calendar)
                    .environment(\.timeZone, TableSnapshot.calendar.timeZone)
                CompleteChartLegend(table: table, data: data, overlay: chart.cleaned().overlay)
            }
            if let note = Self.note(data) {
                Text(note)
                    .foregroundStyle(Theme.cardMetadata)
                    .lineLimit(2)
            }
        }
    }

    /// Vizinhas que quem não distingue vermelho de verde ainda separa. O símbolo e a legenda repetem a pista.
    static let colors: [Color] = [.blue, .orange, .purple, .green, .indigo, .pink]
    static let symbols: [BasicChartSymbolShape] = [.circle, .square, .triangle, .diamond, .plus, .cross]

    // MARK: Texto

    /// O que o desenho não mostra.
    static func note(_ data: TableSnapshot.ChartData) -> String? {
        var parts: [String] = []
        if data.omittedRows > 0 {
            parts.append(
                String(
                    localized: "\(data.omittedRows) linhas sem número", comment: "Nota do gráfico: linhas da tabela que ficaram fora dele"))
        }
        if data.omittedValues > 0 {
            parts.append(
                String(
                    localized: "\(data.omittedValues) valores zero ou negativos",
                    comment: "Nota do gráfico de pizza: valores que ele não mostra"))
        }
        if data.outside > 0 {
            parts.append(
                String(
                    localized: "\(data.outside) valores fora dos limites",
                    comment: "Nota do gráfico: valores que não aparecem porque a pessoa limitou o eixo"))
        }
        if data.omittedColumns > 0 {
            parts.append(
                String(
                    localized: "\(data.omittedColumns) colunas fora do gráfico",
                    comment: "Nota do gráfico: colunas além do máximo de séries"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// O gráfico em palavras: o tipo, cada série com o maior e o menor valor, a tendência e o que ficou fora.
    static func spokenParts(of table: TableSnapshot, _ chart: TableSnapshot.Chart) -> [String] {
        let data = table.chartData(chart)
        var parts = [chart.kind.spokenName]
        if let highest = data.bins.max(by: { $0.count < $1.count }) {
            parts.append(
                String(localized: "\(data.bins.reduce(0) { $0 + $1.count }) valores", comment: "Quantos valores um gráfico mostra"))
            parts.append(
                String(
                    localized: "faixa mais cheia: \(binText(highest)), com \(highest.count)",
                    comment: "Fala do histograma: a faixa com mais valores e quantos são"))
        }
        for series in data.series where !series.points.isEmpty {
            parts.append(
                "\(table.columnName(series.id)): "
                    + String(localized: "\(series.points.count) valores", comment: "Quantos valores um gráfico mostra"))
            if let highest = series.points.max(by: { $0.value < $1.value }), let lowest = series.points.min(by: { $0.value < $1.value }) {
                let text = { (point: TableSnapshot.SeriesPoint) in valueText(point, table: table, chart: chart) }
                parts.append(
                    String(
                        localized: "maior: \(highest.label), \(text(highest))",
                        comment: "Fala do gráfico: o nome e o valor do maior ponto"))
                parts.append(
                    String(
                        localized: "menor: \(lowest.label), \(text(lowest))",
                        comment: "Fala do gráfico: o nome e o valor do menor ponto"))
            }
            if let trend = series.trend { parts.append(trendText(trend)) }
        }
        return parts + [note(data)].compactMap(\.self)
    }

    static func valueText(_ point: TableSnapshot.SeriesPoint, table: TableSnapshot, chart: TableSnapshot.Chart) -> String {
        if chart.allowsStacking, chart.stacking == .percent { return point.value.formatted(.percent.precision(.fractionLength(0...1))) }
        let text = TableSnapshot.text(.number(point.value), format: table.columns[point.column].format)
        guard point.high > point.value else { return text }
        return text + " ± " + TableSnapshot.text(.number(point.high - point.value), format: table.columns[point.column].format)
    }

    static func binText(_ bin: TableSnapshot.Bin) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6))
        return "\(bin.lower.formatted(style))–\(bin.upper.formatted(style))"
    }

    /// A equação e o R², ou por que a curva não aparece.
    static func trendText(_ trend: Result<Trend, Trend.Failure>) -> String {
        switch trend {
        case .success(let trend):
            var text = trend.equation()
            if trend.isExact {
                text +=
                    " · "
                    + String(
                        localized: "poucos pontos: a curva passa por todos",
                        comment: "Aviso ao lado da equação da tendência: com tão poucos pontos, o ajuste perfeito não significa nada")
            } else if let rSquared = trend.rSquared {
                text += " · R² = " + rSquared.formatted(.number.precision(.fractionLength(4)))
            }
            return text
        case .failure(.tooFewPoints(let needed)):
            return String(
                localized: "Tendência: são precisos \(needed) pontos com X diferente", comment: "Por que a curva de tendência não aparece")
        case .failure(.needsPositiveX):
            return String(localized: "Tendência: só com X maior que zero", comment: "Por que a curva de tendência não aparece")
        case .failure(.needsPositiveY):
            return String(localized: "Tendência: só com valores maiores que zero", comment: "Por que a curva de tendência não aparece")
        case .failure(.notComputable):
            return String(
                localized: "Tendência: não dá para calcular com estes valores", comment: "Por que a curva de tendência não aparece")
        }
    }
}

#if DEBUG
#Preview("Barras lado a lado", traits: .fixedLayout(width: 360, height: 300)) {
    CompleteChart(table: .measures, chart: .init(kind: .bar, category: 0, values: [1, 2], unit: "cm")).font(CardType.caption).padding(20)
}

#Preview("Dispersão com tendência", traits: .fixedLayout(width: 480, height: 360)) {
    var chart = TableSnapshot.Chart(kind: .scatter, category: 1, values: [2, 3])
    chart.trend = .linear
    chart.errors = [2: 4]
    chart.reference = .init(value: 12, label: "Meta")
    return CompleteChart(table: .measures, chart: chart, readsPointer: true).padding(20)
}
#endif
