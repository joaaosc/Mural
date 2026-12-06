import SwiftUI

extension EnvironmentValues {
    /// O nível de efeitos visuais valendo na janela. É lido UMA vez da preferência, na raiz da janela
    /// (`visualEffectsLevelFromPreferences`), e repassado pelo ambiente: os efeitos que moram em cada cartão perguntam aqui, em vez de
    /// cada cartão assinar as preferências sozinho. Sem a raiz (prévia, painel avulso), vale o padrão.
    @Entry var visualEffectsLevel = VisualEffectsLevel.default
}

/// Lê a preferência do nível de efeitos e a entrega ao ambiente da janela.
private struct VisualEffectsLevelFromPreferences: ViewModifier {
    @AppStorage(VisualEffectsLevel.storageKey) private var level = VisualEffectsLevel.default

    func body(content: Content) -> some View {
        content.environment(\.visualEffectsLevel, level)
    }
}

extension View {
    /// Põe o nível de efeitos escolhido nos Ajustes no ambiente de tudo o que está dentro (a raiz da janela do Buvard).
    func visualEffectsLevelFromPreferences() -> some View {
        modifier(VisualEffectsLevelFromPreferences())
    }
}

extension VisualEffectsLevel {
    /// A frase de apoio do seletor nos Ajustes: o que o nível escolhido faz.
    nonisolated var explanation: String {
        switch self {
        case .full:
            String(
                localized: "Respostas de luz e movimento nos cartões, nas pastas e nas ligações, e fundos animados.",
                comment: "Explicação do nível Completos dos efeitos visuais, nos Ajustes")
        case .subtle:
            String(
                localized: "Só as respostas curtas a uma ação (cartões, pastas, ligações); nada fica em movimento depois.",
                comment: "Explicação do nível Sutis dos efeitos visuais, nos Ajustes")
        case .off:
            String(
                localized: "Sem efeitos de luz: tudo muda de estado direto, sem animação extra.",
                comment: "Explicação do nível Desligados dos efeitos visuais, nos Ajustes")
        }
    }
}
