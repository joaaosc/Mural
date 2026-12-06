import Foundation
import MuralBook

/// Um achado da busca no livro, pronto para a lista do painel: o capítulo, o trecho em volta e onde, no texto do capítulo, ele está.
nonisolated struct BookSearchHit: Equatable, Identifiable, Sendable {
    /// Posição na lista de achados (também o número do id de acessibilidade da linha).
    let id: Int
    /// Posição do capítulo na ordem de leitura do leitor.
    let chapterIndex: Int
    /// Título do capítulo no sumário; vazio quando o sumário não o cita.
    let chapterTitle: String
    /// Onde o achado está no texto do capítulo (0 a 1). É uma fração do TEXTO, não da página: imagens, títulos grandes e tabelas
    /// ocupam mais espaço do que têm de texto, então a página que ela indica é aproximada.
    let fraction: Double
    /// O trecho do texto em volta do achado, numa linha só.
    let snippet: String

    /// "Capítulo 3 · Os faróis" (ou só "Capítulo 3" sem título): o rótulo da linha.
    var label: String {
        chapterTitle.isEmpty
            ? String(
                localized: "Capítulo \(chapterIndex + 1)", comment: "Onde está o achado da busca no livro; o valor é o número do capítulo")
            : String(
                localized: "Capítulo \(chapterIndex + 1) · \(chapterTitle)",
                comment: "Onde está o achado da busca no livro. Os valores são o número e o título do capítulo.")
    }

    /// O achado como a lista do painel de leitura o conhece (o mesmo molde do PDF: o "lugar" é o capítulo).
    var panelHit: PDFSearchHit {
        PDFSearchHit(id: id, pageIndex: chapterIndex, pageLabel: label, snippet: snippet)
    }
}

/// A busca no texto de um livro (EPUB), capítulo por capítulo, fora do ator principal. Ignora maiúsculas e acentos, como a do PDF.
///
/// O texto vem de `EpubText` (sem marcas, `head`, `script` nem `style`) e fica guardado enquanto o livro está aberto, dentro de um
/// teto: a segunda letra digitada não lê o zip de novo. Cada busca olha `Task.isCancelled` a cada capítulo, então trocar o texto
/// cancela a anterior sem esperar o livro inteiro. Para no teto de achados (`maxResults`), como o PDF.
actor BookTextSearch {
    static let maxResults = 500
    /// Teto do texto guardado entre buscas (em bytes UTF-16); passando dele, o capítulo é relido a cada busca.
    static let maxCachedBytes = 48 * 1024 * 1024

    private static let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// O que uma busca já achou e se acabou.
    struct Progress: Sendable {
        let hits: [BookSearchHit]
        let isFinished: Bool
        let isCapped: Bool
    }

    private let archive: ZipArchive
    private let chapterPaths: [String]
    private let titles: [String]
    private var texts: [Int: NSString] = [:]
    private var cachedBytes = 0

    init(archive: ZipArchive, chapterPaths: [String], titles: [String]) {
        self.archive = archive
        self.chapterPaths = chapterPaths
        self.titles = titles
    }

    /// Busca `query` (já sem espaços nas pontas) em todos os capítulos, avisando `onProgress` a cada capítulo que trouxe achados e
    /// ao fim. Cancelada, volta sem avisar mais nada.
    func search(
        for query: String, limit: Int = BookTextSearch.maxResults, onProgress: @MainActor @Sendable (Progress) -> Void
    ) async {
        guard !query.isEmpty else { return }
        var hits: [BookSearchHit] = []
        for chapter in chapterPaths.indices {
            guard !Task.isCancelled else { return }
            let text = chapterText(chapter)
            let found = Self.matches(
                in: text, query: query, chapter: chapter, title: titles.indices.contains(chapter) ? titles[chapter] : "",
                firstID: hits.count, limit: limit - hits.count)
            hits += found.hits
            if found.hasMore {
                guard !Task.isCancelled else { return }
                await onProgress(Progress(hits: hits, isFinished: true, isCapped: true))
                return
            }
            if !found.hits.isEmpty {
                guard !Task.isCancelled else { return }
                await onProgress(Progress(hits: hits, isFinished: false, isCapped: false))
            }
        }
        guard !Task.isCancelled else { return }
        await onProgress(Progress(hits: hits, isFinished: true, isCapped: false))
    }

    /// Os achados de `query` no texto de um capítulo, até `limit`; `hasMore` diz que havia mais do que `limit`.
    nonisolated static func matches(
        in text: NSString, query: String, chapter: Int, title: String, firstID: Int, limit: Int
    ) -> (hits: [BookSearchHit], hasMore: Bool) {
        guard !query.isEmpty, text.length > 0 else { return ([], false) }
        var hits: [BookSearchHit] = []
        var cursor = 0
        while cursor < text.length {
            let found = text.range(of: query, options: options, range: NSRange(location: cursor, length: text.length - cursor))
            guard found.location != NSNotFound else { break }
            if hits.count >= max(0, limit) { return (hits, true) }
            hits.append(
                BookSearchHit(
                    id: firstID + hits.count, chapterIndex: chapter, chapterTitle: title,
                    fraction: Double(found.location) / Double(text.length),
                    snippet: PDFSearchHit.snippet(in: text, around: found)))
            // Sempre avança ao menos um caractere: uma comparação sem acento pode devolver um trecho de tamanho zero.
            cursor = max(NSMaxRange(found), found.location + 1)
        }
        return (hits, false)
    }

    // MARK: Texto dos capítulos

    private func chapterText(_ chapter: Int) -> NSString {
        if let cached = texts[chapter] { return cached }
        // Capítulo ilegível vira texto vazio: o resto do livro continua sendo buscado.
        let text = ((try? EpubText(path: chapterPaths[chapter], in: archive))?.text ?? "") as NSString
        let cost = text.length * 2
        if cachedBytes + cost <= Self.maxCachedBytes {
            texts[chapter] = text
            cachedBytes += cost
        }
        return text
    }
}
