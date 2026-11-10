import Foundation

/// Um achado da busca no PDF, já pronto para a lista do painel: a página e o trecho em volta. Só valores simples; a seleção do
/// `PDFKit` (que realça e leva o documento até o achado) fica com quem busca (`PDFDocumentSearch`).
nonisolated struct PDFSearchHit: Equatable, Identifiable, Sendable {
    /// Posição na lista de achados (também o número do id de acessibilidade da linha).
    let id: Int
    /// Índice da página, a partir de 0.
    let pageIndex: Int
    /// Como o próprio PDF chama a página ("iv", "12"); sem rótulo, o número dela.
    let pageLabel: String
    /// O trecho do texto da página em volta do achado, numa linha só.
    let snippet: String

    /// O trecho em volta do achado: até `before` caracteres antes e `after` depois, quebras de linha viradas em espaço e reticências
    /// onde o texto continua. Nunca corta no meio de um caractere composto (acento solto, emoji).
    static func snippet(in text: NSString, around range: NSRange, before: Int = 30, after: Int = 60) -> String {
        guard range.location != NSNotFound, range.location >= 0, NSMaxRange(range) <= text.length else { return "" }
        let start = max(0, range.location - before)
        let end = min(text.length, NSMaxRange(range) + after)
        let window = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        let piece = text.substring(with: window).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (window.location > 0 ? "…" : "") + piece + (NSMaxRange(window) < text.length ? "…" : "")
    }
}
