import MuralKit
import SwiftUI

/// As contas de um gráfico de função, com a cor de cada curva, e o valor dos controles.
struct PlotLegend: View {
    let plot: PlotSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(plot.expressions.enumerated()), id: \.offset) { index, expression in
                HStack(spacing: 5) {
                    if plot.expressions.count > 1 {
                        Capsule().fill(CompleteChart.colors[index]).frame(width: 10, height: 3)
                    }
                    Text(verbatim: "y = \(expression)").lineLimit(1)
                }
            }
            if !plot.controls.isEmpty {
                Text(plot.controls.map { "\($0.name) = \(PlotCurves.text($0.value))" }.joined(separator: " · "))
                    .foregroundStyle(Theme.cardMetadata)
                    .lineLimit(1)
            }
        }
        .monospacedDigit()
    }
}
