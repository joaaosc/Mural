import Foundation
import Testing

@testable import Mural

/// O trecho em volta do achado que a lista de busca mostra.
@MainActor
@Suite("Trecho do achado na busca")
struct PDFSearchHitTests {
    @Test("Corta em volta do achado e marca com reticências onde o texto continua")
    func cutsAroundTheMatch() {
        let text = "0123456789 abcdefghij KLMNOP qrstuvwxyz 0123456789" as NSString
        let snippet = PDFSearchHit.snippet(in: text, around: text.range(of: "KLMNOP"), before: 5, after: 5)
        #expect(snippet == "…ghij KLMNOP qrst…")
    }

    @Test("No começo ou no fim do texto não há reticências desse lado")
    func noEllipsisAtTheEdges() {
        let text = "ALVO no começo e no fim ALVO" as NSString
        #expect(PDFSearchHit.snippet(in: text, around: NSRange(location: 0, length: 4), before: 10, after: 3) == "ALVO no…")
        #expect(PDFSearchHit.snippet(in: text, around: NSRange(location: 24, length: 4), before: 3, after: 10) == "…im ALVO")
    }

    @Test("Quebras de linha viram espaço")
    func newlinesBecomeSpaces() {
        let text = "linha um\nlinha dois com ALVO aqui\n\nlinha três" as NSString
        let snippet = PDFSearchHit.snippet(in: text, around: text.range(of: "ALVO"), before: 100, after: 100)
        #expect(snippet == "linha um linha dois com ALVO aqui linha três")
    }

    @Test("Não corta um caractere composto ao meio")
    func keepsComposedCharactersWhole() {
        // "é" decomposto: e + acento. O corte de 2 caracteres antes do achado cairia sobre o acento.
        let text = "xe\u{0301} ALVO" as NSString
        let snippet = PDFSearchHit.snippet(in: text, around: text.range(of: "ALVO"), before: 2, after: 0)
        #expect(snippet == "…e\u{0301} ALVO")
    }

    @Test("Faixa inválida dá texto vazio")
    func invalidRangeIsEmpty() {
        let text = "abc" as NSString
        #expect(PDFSearchHit.snippet(in: text, around: NSRange(location: NSNotFound, length: 0)) == "")
        #expect(PDFSearchHit.snippet(in: text, around: NSRange(location: 2, length: 5)) == "")
    }
}
