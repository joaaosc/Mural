import Foundation
import Testing

@testable import MuralKit

@Suite("Detector do jeito de colar texto")
struct PasteKindDetectorTests {
    private func detect(_ text: String, embeds: Bool = false, images: Bool = false) -> PasteKindSuggestion {
        PasteKindDetector.detect(text: text, hasEmbeds: embeds, hasImages: images)
    }

    private let long = String(repeating: "palavra ", count: 40)

    @Test("Texto em branco não oferece nada")
    func blank() {
        #expect(detect("  \n ").options.isEmpty)
        #expect(detect("").options.isEmpty)
    }

    @Test("Texto vem primeiro e endereços também oferecem links com a contagem")
    func links() {
        let result = detect("https://example.com/a\nhttps://example.com/b")
        #expect(result.suggested == .text)
        #expect(result.options == [.text, .links(count: 2)])
        #expect(result.unavailable.isEmpty)
        #expect(PasteKind.links(count: 2).itemKind == nil)
    }

    @Test("Texto curto, longo ou com tarefas só oferece nota, inclusive com anexos")
    func textOnly() {
        for text in ["Oi", long, "- a\n- b", "1. a\n2. b", "[ ] a\n[x] b"] {
            for (embeds, images) in [(false, false), (true, false), (false, true), (true, true)] {
                let result = detect(text, embeds: embeds, images: images)
                #expect(result.suggested.itemKind == .text)
                #expect(result.options == [.text] && result.unavailable.isEmpty)
            }
        }
    }

    @Test("Com cartões ou imagens, links ficam indisponíveis e a nota é preservada")
    func vetoes() {
        for (embeds, images) in [(true, false), (false, true), (true, true)] {
            let links = detect("https://example.com/a", embeds: embeds, images: images)
            #expect(links.suggested == .text)
            #expect(links.unavailable == [.links(count: 1): "Cartões de link não guardam imagens nem cartões"])
        }
    }

    @Test("A sugestão sempre está entre as opções e nunca é um tipo indisponível")
    func suggestedIsAlwaysOfferedAndAvailable() {
        let texts = ["Oi", "- a\n- b", "1. a\n2. b", "https://example.com", long, "https://example.com\nhttps://example.org"]
        for text in texts {
            for (embeds, images) in [(false, false), (true, false), (false, true), (true, true)] {
                let result = detect(text, embeds: embeds, images: images)
                #expect(result.options.contains(result.suggested), "\(text) \(embeds) \(images)")
                #expect(result.unavailable[result.suggested] == nil, "\(text) \(embeds) \(images)")
            }
        }
    }
}
