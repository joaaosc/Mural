import Foundation

/// Por que a busca de livros na loja não trouxe uma lista.
nonisolated enum BookSearchError: Error, Equatable, Sendable {
    /// Sem rede, ou a loja não respondeu a tempo.
    case offline
    /// A loja limitou os pedidos (403 ou 429): passageiro.
    case rateLimited
    /// A resposta não é o JSON esperado, passou do limite de tamanho ou veio com outro status de erro.
    case unreadable

    var message: String {
        switch self {
        case .offline: String(localized: "Sem conexão com a loja de livros.", comment: "Erro na busca de livros")
        case .rateLimited:
            String(localized: "A loja de livros limitou os pedidos; tente de novo em instantes.", comment: "Erro na busca de livros")
        case .unreadable:
            String(localized: "A loja de livros respondeu de um jeito que não deu para ler.", comment: "Erro na busca de livros")
        }
    }
}
