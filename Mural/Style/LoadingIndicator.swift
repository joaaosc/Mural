import SwiftUI

/// Indicador de carregamento pequeno, desenhado pelo SwiftUI. O `ProgressView` do macOS é uma view do AppKit, e o AppKit
/// dentro de uma camada filtrada (`colorEffect`, `distortionEffect` do mural) não desenha: aparece o ícone de espaço reservado.
/// Um símbolo SF passa pelos filtros normalmente. Com "Reduzir movimento", fica parado.
struct LoadingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "progress.indicator")
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .symbolEffect(.variableColor.iterative.reversing, isActive: !reduceMotion)
            .frame(width: 16, height: 16)
            .accessibilityLabel("Carregando")
    }
}

#if DEBUG
#Preview("Sob filtro desligado", traits: .fixedLayout(width: 260, height: 90)) {
    HStack(spacing: 40) {
        VStack {
            ProgressView().controlSize(.small)
                .colorEffect(ShaderLibrary.default.muralCardEmphasis(.color(Theme.canvas), .float(1)), isEnabled: false)
            Text("ProgressView")
        }
        VStack {
            LoadingIndicator()
                .colorEffect(ShaderLibrary.default.muralCardEmphasis(.color(Theme.canvas), .float(1)), isEnabled: false)
            Text("LoadingIndicator")
        }
    }
    .font(.caption)
    .padding(20)
}
#endif
