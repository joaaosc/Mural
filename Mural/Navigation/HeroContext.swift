import SwiftUI

/// Liga um cartão à tela que ele abre, para a tela "crescer" a partir do cartão.
///
/// No macOS a transição de zoom da navegação não existe; aqui o cartão some e a
/// tela de destino entra na mesma animação, com o mesmo id, e o SwiftUI interpola
/// os dois retângulos. Com Reduzir Movimento ligado, o efeito é desligado.
struct HeroContext {
    var namespace: Namespace.ID
    var isEnabled: Bool
    /// Ids dos cartões abertos agora (o cartão dá lugar a um espaço vazio).
    var presented: Set<UUID>

    /// O que o cartão `id` precisa da transição. Entregar o conjunto inteiro a cada cartão faria todos reavaliarem sempre que
    /// ele muda (ao entrar e ao sair de uma pasta); com só o booleano deste cartão, o valor dos outros não muda.
    func card(_ id: UUID) -> CardHero {
        CardHero(namespace: namespace, isEnabled: isEnabled, isPresented: presented.contains(id))
    }
}

/// A transição vista de um cartão: o espaço de nomes, se ela está ligada e se é este cartão que está aberto.
struct CardHero {
    var namespace: Namespace.ID
    var isEnabled: Bool
    var isPresented: Bool
}

extension View {
    @ViewBuilder
    func heroLink(_ id: UUID, _ context: HeroContext) -> some View {
        if context.isEnabled {
            matchedGeometryEffect(id: id, in: context.namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func heroLink(_ id: UUID, _ card: CardHero) -> some View {
        if card.isEnabled {
            matchedGeometryEffect(id: id, in: card.namespace)
        } else {
            self
        }
    }
}
