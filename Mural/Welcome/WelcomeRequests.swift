import Observation

/// O pedido de abrir a tela de boas-vindas (Ajuda › Boas-vindas ao Buvard). Fica à parte das abas para o menu e a janela não
/// precisarem se conhecer; o pedido espera a janela principal, que o consome ao aparecer.
@MainActor
@Observable
final class WelcomeRequests {
    static let shared = WelcomeRequests()

    private(set) var isPending = false

    func request() {
        isPending = true
    }

    /// Entrega o pedido uma vez só.
    func take() -> Bool {
        defer { isPending = false }
        return isPending
    }
}
