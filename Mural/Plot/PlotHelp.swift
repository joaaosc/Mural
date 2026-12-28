import SwiftUI

/// O que se pode escrever numa função, com as regras em que as calculadoras discordam.
struct PlotHelp: View {
    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
            line("2x + 1,5", "Vírgula e ponto são decimais: 1.000 vale 1.")
            line("a*sin(b*x)", "Outras letras viram controles deslizantes.")
            line("sin cos tan ln log sqrt abs exp", "Ângulos em radianos. sen, tg e raiz também servem.")
            line("max(x; 2)", "Ponto e vírgula separa os valores.")
            line("-3^2 = -9", "A potência vem antes do sinal. No Excel, 9.")
            line("2^3^2 = 512", "Potências se resolvem de cima para baixo. No Excel, 64.")
        }
        .padding(16)
        .frame(width: 460)
    }

    private func line(_ example: String, _ text: LocalizedStringKey) -> some View {
        GridRow {
            Text(verbatim: example).monospaced()
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if DEBUG
#Preview { PlotHelp() }
#endif
