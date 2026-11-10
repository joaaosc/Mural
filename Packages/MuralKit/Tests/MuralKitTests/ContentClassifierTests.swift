import Foundation
import Testing

@testable import MuralKit

@Suite("Classificação de conteúdo")
struct ContentClassifierTests {
    @Test(
        "Extensões conhecidas viram o tipo certo",
        arguments: [
            ("foto.jpeg", ItemKind.image), ("foto.PNG", .image), ("foto.heic", .image),
            ("clip.mov", .video), ("clip.mp4", .video),
            ("gravacao.m4a", .audio), ("faixa.mp3", .audio), ("som.wav", .audio),
            ("doc.pdf", .pdf), ("nota.txt", .text), ("nota.md", .text), ("livro.epub", .book), ("LIVRO.EPUB", .book),
        ])
    func classifiesFiles(name: String, expected: ItemKind) {
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/\(name)")) == expected)
    }

    @Test("Extensão desconhecida e texto rico não são importados")
    func rejectsUnknown() {
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.xyz123")) == nil)
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.rtf")) == nil, "viraria nota com o código RTF")
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.html")) == nil)
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/x.zip")) == nil, "zip vira referência, não cartão")
    }

    @Test("Texto curto vira post-it, longo vira nota, com marcadores vira lista")
    func classifiesText() {
        #expect(ContentClassifier.kind(forText: "Ligar para o marceneiro") == .sticky)
        #expect(ContentClassifier.kind(forText: String(repeating: "palavra ", count: 40)) == .text)
        #expect(ContentClassifier.kind(forText: "Compras\n- pão\n- leite") == .checklist)
        #expect(ContentClassifier.kind(forText: "Só um item\n- pão") == .sticky)
    }

    @Test("Título vem da primeira linha, sem marcadores e encurtado")
    func titles() {
        #expect(ContentClassifier.title(forText: "# Ideias\ncorpo") == "Ideias")
        #expect(ContentClassifier.title(forText: String(repeating: "a", count: 80)).hasSuffix("…"))
        #expect(ContentClassifier.title(forText: "   ") == "Nota")
    }
}
