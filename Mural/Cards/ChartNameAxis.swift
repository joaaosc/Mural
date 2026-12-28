import Charts
import SwiftUI

/// Os nomes embaixo de um gráfico, na ordem em que aparecem. O eixo do sistema leva um tempo que cresce com o quadrado do número de
/// nomes, mesmo mostrando doze deles (com 2.000, a janela para por segundos); o desenho, não. Com muitos nomes, só o texto é nosso.
struct ChartNameAxis: ViewModifier {
    let names: [Name]

    struct Name: Equatable {
        let key: String
        let label: String
    }

    static let maximumSystemNames = 60

    func body(content: Content) -> some View {
        let labels = Dictionary(names.map { ($0.key, $0.label) }, uniquingKeysWith: { first, _ in first })
        if names.count <= Self.maximumSystemNames {
            content.chartXAxis {
                AxisMarks(values: TableChart.spread(names.map(\.key), over: 12)) { value in
                    AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 4)) {
                        Text(value.as(String.self).flatMap { labels[$0] } ?? "").lineLimit(1)
                    }
                }
            }
        } else {
            VStack(spacing: 6) {
                content
                    .chartXAxis(.hidden)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            if let plot = proxy.plotFrame.map({ geometry[$0] }) { texts(labels, proxy: proxy, plot: plot) }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                // O lugar dos nomes, com a altura da fonte em uso.
                Text(verbatim: " ").accessibilityHidden(true)
            }
        }
    }

    /// Cada nome começa no risco do seu lugar e vai no máximo até o risco seguinte: nunca se encostam.
    private func texts(_ labels: [String: String], proxy: ChartProxy, plot: CGRect) -> some View {
        let shown = TableChart.spread(names.map(\.key), over: min(12, max(1, Int(plot.width / 60))))
        let width = plot.width / CGFloat(max(1, shown.count))
        return ForEach(shown, id: \.self) { key in
            if let x = proxy.position(forX: key) {
                Rectangle().fill(.tertiary).frame(width: 1, height: 5).position(x: plot.minX + x, y: plot.maxY + 2.5)
                Text(labels[key] ?? "")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: max(0, width - 8), alignment: .leading)
                    .frame(height: 0, alignment: .top)
                    .position(x: plot.minX + x + width / 2 - 1, y: plot.maxY + 6)
            }
        }
    }
}
