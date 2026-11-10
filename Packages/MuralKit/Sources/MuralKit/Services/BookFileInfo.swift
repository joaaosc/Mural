import Foundation
import MuralBook

/// O que um arquivo EPUB diz do livro além do título (que o cartão já guarda): o primeiro autor e a imagem da capa. Serve ao
/// desenho do cartão e da página do livro, que não importam `MuralBook` por conta própria.
public struct BookFileInfo: Sendable {
    public let author: String?
    /// Bytes da imagem de capa como estão no livro (JPEG, PNG…); `nil` sem capa declarada, ilegível ou acima de `maximumCoverBytes`.
    public let coverData: Data?

    /// Capa maior que isto é ignorada: o cartão mostra o tecido em vez de decodificar uma imagem de dezenas de MiB.
    public static let maximumCoverBytes = 8 * 1024 * 1024
    /// Mesmo teto do autor no cartão de app (`AppLinkBook`).
    private static let maximumAuthorLength = 500

    /// Lê o EPUB (zip mapeado em memória, sem copiar). `nil` se não abrir como EPUB; os mesmos tetos do importador valem.
    public static func read(at url: URL) -> BookFileInfo? {
        guard let archive = try? ZipArchive(url: url), let package = try? EpubPackage(archive: archive) else { return nil }
        let author = package.authors
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            .map { String($0.prefix(maximumAuthorLength)) }
        let cover = package.coverImage.flatMap { item -> Data? in
            guard let entry = archive.entry(named: item.path), entry.size <= maximumCoverBytes else { return nil }
            return try? archive.data(for: entry)
        }
        return BookFileInfo(author: author, coverData: cover)
    }
}
