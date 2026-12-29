import Foundation
import MuralKit
import MuralSearch

extension DocumentTextCache {
    /// O cache de texto dos documentos dentro de `Caches/` do app: o sistema pode apagá-lo (o texto é refeito) e nada do
    /// conteúdo dos documentos fica fora dele.
    static let standard: DocumentTextCache? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        .map { DocumentTextCache(directory: $0.appendingPathComponent("Mural/DocumentText", isDirectory: true)) }
}

extension ImageTextCache {
    static let standard: ImageTextCache? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        .map { ImageTextCache(directory: $0.appendingPathComponent("Mural/ImageText", isDirectory: true)) }
}

extension LibrarySearchModel {
    /// Um pedido de extração para cada PDF, EPUB e imagem do mural, apontando para o arquivo na pasta `Items/` do pacote. Sem o arquivo no
    /// disco ainda (importado e não gravado), o indexador simplesmente pula o pedido.
    ///
    /// Devolve `nil` quando a pasta do mural não foi achada (rota sem mural): NÃO é "sem documentos". Quem chama não pode contar
    /// os arquivos desse mural como inexistentes, senão a poda do cache apagaria o texto dos PDFs dele.
    func documentJobs(for board: Board, boardID: BoardID, route: BoardRoute) async -> [DocumentTextIndexer.Job]? {
        let documents = board.items.filter {
            ($0.kind == .pdf || $0.kind == .book || ($0.kind == .image && $0.fileReference == nil)) && $0.fileName != nil
        }
        guard !documents.isEmpty else { return [] }
        guard let package = try? await library.repository(for: route).packageURL(for: boardID) else { return nil }
        let items = package.appendingPathComponent("Items", isDirectory: true)
        return documents.compactMap { item in
            guard let name = item.fileName, DocumentTextCache.isPlainFileName(name) else { return nil }
            return DocumentTextIndexer.Job(
                id: .item(boardID, item.id), fileURL: items.appendingPathComponent(name), fileName: name,
                kind: item.kind == .image ? .image : item.kind == .pdf ? .pdf : .epub)
        }
    }
}
