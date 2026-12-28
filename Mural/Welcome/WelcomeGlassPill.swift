import SwiftUI

/// Fundo do palco de mural em uma view-folha: ler `Theme` só aqui evita reavaliar a árvore toda quando a paleta muda.
struct WelcomeStageBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Theme.canvas, Theme.canvasDeep], startPoint: .top, endPoint: .bottom)
    }
}

/// Fundo do palco de tema das boas-vindas em uma view-folha: segue `ThemeStore.shared.defaultPalette` diretamente,
/// reagindo à escolha de tema mesmo quando um mural aberto atrás possui tema próprio.
struct WelcomeDefaultStageBackdrop: View {
    var body: some View {
        let colors = ThemeStore.shared.defaultColors
        LinearGradient(colors: [colors.canvas, colors.canvasDeep], startPoint: .top, endPoint: .bottom)
    }
}

/// Fundo de leitura em uma view-folha para a página de leitura das boas-vindas.
struct WelcomeReadingBackdrop: View {
    var body: some View {
        Theme.page
    }
}

/// Fusão suave da base do palco interativo com o painel editorial inferior.
///
/// Adapta-se automaticamente aos modos claro, escuro, alto contraste e Reduzir Transparência, sem travar a folha num fundo
/// preto fixo.
struct WelcomeStageBlend: View {
    var height: CGFloat = 52
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let panelColor = Color(nsColor: .windowBackgroundColor)
        if reduceTransparency {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(.separator)
                    .frame(height: 1)
            }
        } else {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: panelColor.opacity(0.42), location: 0.5),
                    .init(color: panelColor.opacity(0.88), location: 0.84),
                    .init(color: panelColor, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// Botão interno de uma pílula flutuante em Liquid Glass das demonstrações.
///
/// Usa preenchimento semântico translúcido no item ativo em vez de empilhar vidro sobre vidro (HIG › Materials).
struct WelcomeGlassSegmentButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let isSelected: Bool
    var accessibilityIdentifier: String? = nil
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .padding(.horizontal, 11)
                .frame(minHeight: 28)
                .background(highlightFill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }

    private var highlightFill: Color {
        if isSelected {
            return Color.primary.opacity(contrast == .increased ? 0.22 : 0.13)
        }
        if isHovered {
            return Color.primary.opacity(0.06)
        }
        return .clear
    }
}
