import MuralKit
import SwiftUI

/// O nome de cada série ao lado da cor e do símbolo dela, com a equação da tendência embaixo. Só aparece quando há o que distinguir.
struct CompleteChartLegend: View {
    let table: TableSnapshot
    let data: TableSnapshot.ChartData
    var overlay: PlotSnapshot?

    var body: some View {
        if let overlay, let expression = overlay.expressions.first, overlay.function(expression) != nil {
            let values = overlay.controls.map { "\($0.name) = \(PlotCurves.text($0.value))" }.joined(separator: " · ")
            HStack(spacing: 5) {
                Rectangle().fill(.primary).frame(width: 14, height: 1.5)
                Text(verbatim: "y = \(expression)" + (values.isEmpty ? "" : "  (\(values))"))
                    .monospacedDigit()
                    .lineLimit(2)
            }
        }
        if data.series.count > 1 || data.series.contains(where: { $0.trend != nil }) {
            // Uma equação não cabe ao lado de outra: com tendência, uma série por linha.
            let layout =
                data.series.contains { $0.trend != nil }
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(FlowLayout(spacing: 10))
            layout {
                ForEach(Array(data.series.enumerated()), id: \.element.id) { index, series in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        CompleteChart.symbols[index]
                            .fill(CompleteChart.colors[index])
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            if data.series.count > 1 { Text(table.columnName(series.id)).lineLimit(1) }
                            if let trend = series.trend {
                                Text(CompleteChart.trendText(trend))
                                    .monospacedDigit()
                                    .lineLimit(3)
                                    .foregroundStyle(Theme.cardMetadata)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }
}
