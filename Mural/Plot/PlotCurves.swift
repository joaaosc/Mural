import Accessibility
import Charts
import MuralKit
import SwiftUI

/// As curvas de um cartão de função. O sistema calcula os pontos de cada uma e já não liga os dois lados de um salto (`1/x`).
struct PlotCurves: View {
    let plot: PlotSnapshot
    /// A altura presa enquanto se arrasta um controle: um eixo que muda junto esconderia a mudança da curva.
    var heldVertical: PlotSnapshot.Interval?
    var readsPointer = false

    var body: some View {
        let functions = plot.expressions.map(plot.function)
        let vertical = plot.vertical ?? heldVertical ?? plot.suggestedVertical()
        if let vertical {
            Chart {
                ForEach(functions.indices, id: \.self) { index in
                    if let function = functions[index] {
                        LinePlot(x: "x", y: "y", domain: plot.horizontal.minimum...plot.horizontal.maximum, function: function)
                            .foregroundStyle(CompleteChart.colors[index])
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                }
            }
            .chartXScale(domain: plot.horizontal.minimum...plot.horizontal.maximum)
            .chartYScale(domain: vertical.minimum...vertical.maximum)
            .chartXAxis { Self.marks(position: .bottom) }
            .chartYAxis { Self.marks(position: .leading) }
            .chartLegend(.hidden)
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in
                if readsPointer {
                    ChartPointerReader(proxy: proxy, showsColors: plot.expressions.count > 1) { point in
                        guard let x = proxy.value(atX: point.x, as: Double.self) else { return nil }
                        let lines = functions.indices.compactMap { index in
                            functions[index].map { ChartReading.Line(id: index, text: "y = " + Self.text($0(x))) }
                        }
                        return ChartReading(title: "x = " + Self.text(x), lines: lines, x: point.x)
                    }
                }
            }
        } else {
            Text("Nada para desenhar")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private static func marks(position: AxisMarkPosition) -> some AxisContent {
        AxisMarks(preset: .aligned, position: position, values: .automatic(desiredCount: 5)) { value in
            AxisGridLine()
            // O eixo de verdade, um pouco mais forte que a grade.
            if value.as(Double.self) == 0 { AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.secondary) }
            AxisValueLabel()
        }
    }

    /// Fora do domínio a conta não tem valor; dizer isso é melhor que "NaN".
    static func text(_ number: Double) -> String {
        guard number.isFinite else {
            return String(localized: "sem valor", comment: "O valor da função neste ponto não existe, como 1/x em x = 0")
        }
        return number.formatted(.number.precision(.significantDigits(1...5)).grouping(.never))
    }

    /// O gráfico em palavras: as contas e o valor de cada controle.
    static func spokenParts(of plot: PlotSnapshot) -> [String] {
        [String(localized: "Gráfico de função")] + plot.expressions.filter { !$0.isEmpty }.map { "y = \($0)" }
            + plot.controls.map { "\($0.name) = \(text($0.value))" }
    }
}

/// As curvas para o VoiceOver percorrer e ouvir como som.
struct PlotCurvesDescriptor: AXChartDescriptorRepresentable {
    let title: String
    let plot: PlotSnapshot

    /// Mexer num controle muda as curvas sem trocar a view.
    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let new = makeChartDescriptor()
        (descriptor.title, descriptor.summary, descriptor.series) = (new.title, new.summary, new.series)
        (descriptor.xAxis, descriptor.yAxis) = (new.xAxis, new.yAxis)
    }

    func makeChartDescriptor() -> AXChartDescriptor {
        let (low, high) = (plot.horizontal.minimum, plot.horizontal.maximum)
        let step = (high - low) / 60
        let positions = (0...60).map { $0 == 60 ? high : low + step * Double($0) }
        let series = plot.expressions.compactMap { expression -> AXDataSeriesDescriptor? in
            guard let function = plot.function(expression) else { return nil }
            let points = positions.map { ($0, function($0)) }.filter { $0.1.isFinite }.map { AXDataPoint(x: $0.0, y: $0.1) }
            return AXDataSeriesDescriptor(name: "y = \(expression)", isContinuous: true, dataPoints: points)
        }
        let vertical = plot.vertical ?? plot.suggestedVertical() ?? .init(minimum: 0, maximum: 1)
        return AXChartDescriptor(
            title: title, summary: PlotCurves.spokenParts(of: plot).joined(separator: ", "),
            xAxis: AXNumericDataAxisDescriptor(
                title: "x", range: low...high, gridlinePositions: [], valueDescriptionProvider: PlotCurves.text),
            yAxis: AXNumericDataAxisDescriptor(
                title: "y", range: vertical.minimum...vertical.maximum, gridlinePositions: [], valueDescriptionProvider: PlotCurves.text),
            additionalAxes: [], series: series)
    }
}

#if DEBUG
#Preview("Função", traits: .fixedLayout(width: 480, height: 320)) {
    PlotCurves(plot: PlotSnapshot(expressions: ["a*sin(b*x)/x", "1/x", "tan(x)"]), readsPointer: true).padding(20)
}
#endif
