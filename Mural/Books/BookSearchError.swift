import Foundation

/// Por que a busca de livros não trouxe uma lista.
nonisolated enum BookSearchError: Error, Equatable, Sendable {
    /// Sem rede, ou o serviço não respondeu a tempo.
    case offline
    /// O serviço limitou os pedidos (403 ou 429): passageiro.
    case rateLimited
    /// A resposta não é o JSON esperado, passou do limite de tamanho ou veio com outro status de erro.
    case unreadable

    /// Mensagem padrão (loja Apple Books — Rota A).
    var message: String {
        message(for: .appleBooks)
    }

    func message(for source: BookSearchSource) -> String {
        switch source {
        case .appleBooks:
            switch self {
            case .offline: String(localized: "Sem conexão com a loja de livros.", comment: "Erro na busca de livros")
            case .rateLimited:
                String(localized: "A loja de livros limitou os pedidos; tente de novo em instantes.", comment: "Erro na busca de livros")
            case .unreadable:
                String(localized: "A loja de livros respondeu de um jeito que não deu para ler.", comment: "Erro na busca de livros")
            }
        case .openLibrary:
            switch self {
            case .offline:
                String(localized: "Sem conexão com o catálogo de livros.", comment: "Erro na busca de livros na Open Library")
            case .rateLimited:
                String(
                    localized: "O catálogo de livros limitou os pedidos; tente de novo em instantes.",
                    comment: "Erro na busca de livros na Open Library")
            case .unreadable:
                String(
                    localized: "O catálogo de livros respondeu de um jeito que não deu para ler.",
                    comment: "Erro na busca de livros na Open Library")
            }
        }
    }
}
