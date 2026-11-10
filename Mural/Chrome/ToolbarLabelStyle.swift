import SwiftUI

/// Ícone com legenda embaixo, como os itens "ícone e texto" das barras do macOS.
/// Sem legenda, fica só o ícone (a dica e a acessibilidade continuam com o título).
struct ToolbarLabelStyle: LabelStyle {
    var showsTitle: Bool
    /// Ícone e legenda lado a lado, numa linha só (o Voltar dentro de uma página).
    var isInline = false

    func makeBody(configuration: Configuration) -> some View {
        if isInline {
            HStack(spacing: 5) {
                configuration.icon
                    .imageScale(.medium)
                configuration.title
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 6)
            .frame(minHeight: FloatingToolbar.compactControlHeight)
            .contentShape(.rect)
        } else {
            stacked(configuration)
        }
    }

    private func stacked(_ configuration: Configuration) -> some View {
        VStack(spacing: 3) {
            configuration.icon
                .font(.body.weight(.medium))
                .imageScale(.large)
                .frame(height: 18)
            if showsTitle {
                configuration.title
                    .font(.caption2)
                    .lineLimit(1)
            }
        }
        .frame(minWidth: showsTitle ? 56 : 30, minHeight: showsTitle ? 42 : 30)
        .contentShape(.rect)
    }
}
