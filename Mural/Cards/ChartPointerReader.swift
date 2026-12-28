import Charts
import SwiftUI

/// O que o gráfico diz no lugar do ponteiro.
struct ChartReading: Equatable {
    struct Line: Equatable, Identifiable {
        /// O número da série, que dá a cor e o símbolo.
        var id: Int
        var text: String
    }

    var title: String
    var lines: [Line]
    var x: CGFloat
    /// Só quando o que se lê é um ponto, com lugar nos dois eixos.
    var y: CGFloat?
}

/// O valor sob o ponteiro. Mora numa camada própria: mexer o ponteiro redesenha só a etiqueta, e não os pontos.
/// Quem usa o VoiceOver lê os mesmos valores pelo descritor do gráfico.
struct ChartPointerReader: View {
    let proxy: ChartProxy
    /// Com uma série só, a cor não diz nada.
    let showsColors: Bool
    let read: (CGPoint) -> ChartReading?

    @State private var reading: ChartReading?

    var body: some View {
        GeometryReader { geometry in
            if let anchor = proxy.plotFrame {
                let plot = geometry[anchor]
                Color.clear
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        let found: ChartReading? = if case .active(let point) = phase { read(point) } else { nil }
                        if found != reading { reading = found }
                    }
                    .overlay { mark(in: plot.size) }
                    .frame(width: plot.width, height: plot.height)
                    .offset(x: plot.minX, y: plot.minY)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func mark(in size: CGSize) -> some View {
        if let reading {
            if let y = reading.y {
                Circle().strokeBorder(.primary, lineWidth: 1.5).frame(width: 14, height: 14).position(x: reading.x, y: y)
            } else {
                Rectangle().fill(.secondary).frame(width: 1).position(x: reading.x, y: size.height / 2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(reading.title).foregroundStyle(.secondary).lineLimit(1)
                ForEach(reading.lines) { line in
                    HStack(spacing: 5) {
                        if showsColors {
                            CompleteChart.symbols[line.id].fill(CompleteChart.colors[line.id]).frame(width: 7, height: 7)
                        }
                        Text(line.text).monospacedDigit().lineLimit(1)
                    }
                }
            }
            .padding(8)
            .background(.regularMaterial, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
            .padding(6)
            // No canto oposto ao ponteiro, para nunca cobrir o que se está lendo.
            .frame(width: size.width, height: size.height, alignment: reading.x > size.width / 2 ? .topLeading : .topTrailing)
            .allowsHitTesting(false)
        }
    }
}
