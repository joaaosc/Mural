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
    /// Põe o nível de efeitos escolhido nos Ajustes no ambiente de tudo o que está dentro (a raiz da janela do Mural).
    func visualEffectsLevelFromPreferences() -> some View {
        modifier(VisualEffectsLevelFromPreferences())
    }
}

/// A pergunta que todo efeito transitório novo faz antes de tocar: o nível escolhido nos Ajustes e "Reduzir movimento" do sistema.
/// Serve às camadas que existem em poucas cópias (a janela, uma barra, uma folha), por isso lê a preferência direto, sem depender de
/// a raiz da janela ter posto o nível no ambiente (o popover do tema e as folhas têm árvore própria).
struct TransientEffects: DynamicProperty {
    @AppStorage(VisualEffectsLevel.storageKey) private var level = VisualEffectsLevel.default
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var isAllowed: Bool { level.allowsTransient(reduceMotion: reduceMotion) }
}

extension VisualEffectsLevel {
    /// A frase de apoio do seletor nos Ajustes: o que o nível escolhido faz.
    nonisolated var explanation: String {
        switch self {
        case .full: "Luz e movimento ao mostrar a lista lateral, clicar nos controles, abrir telas e trocar o tema, e fundos animados."
        case .subtle: "Só as respostas curtas a uma ação (lista lateral, cliques, telas, tema); nada fica em movimento depois."
        case .off: "Sem efeitos de luz: tudo muda de estado direto, sem animação extra."
        }
    }
}
