import Foundation

/// De onde vêm os resultados da busca de livros. Real: a loja da Apple; falso: lista fixa de testes e prévias.
nonisolated protocol BookSearchProviding: Sendable {
    /// Procura `term` e devolve até 25 livros, na ordem da loja.
    /// - Throws: `BookSearchError`, ou `CancellationError` se a tarefa for cancelada.
    func search(_ term: String) async throws -> [BookSearchResult]
}
