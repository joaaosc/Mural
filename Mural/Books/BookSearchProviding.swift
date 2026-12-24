import Foundation

/// De onde vêm os resultados da busca de livros: catálogo aberto Open Library (Rota B), loja da Apple (Rota A, preservada) ou
/// lista fixa de testes e prévias.
nonisolated protocol BookSearchProviding: Sendable {
    /// Qual catálogo este provedor consulta, para a folha ajustar cabeçalho, créditos e mensagens.
    var source: BookSearchSource { get }

    /// Procura `term` e devolve até 25 livros, na ordem do catálogo.
    /// - Throws: `BookSearchError`, ou `CancellationError` se a tarefa for cancelada.
    func search(_ term: String) async throws -> [BookSearchResult]
}

nonisolated extension BookSearchProviding {
    var source: BookSearchSource { .appleBooks }
}
