import Foundation
import MuralExtensions
import Testing

@testable import Mural

@Suite("Tamanho das palavras na nuvem")
@MainActor
struct WordCloudLayoutTests {
    @Test("Peso fora de ordem e muito alto não passa da faixa de tamanhos, e o mais pesado vem primeiro")
    func clampsAndOrders() {
        let sizes = WordCloudLayout.sizes([WeightedWord(word: "a", weight: 1), WeightedWord(word: "b", weight: 1_000_000)])
        #expect(sizes.map(\.word) == ["b", "a"])
        #expect(sizes.allSatisfy { (12...44).contains($0.size) })
        #expect(sizes.first?.size == 44)
    }

    @Test("Empate de peso fica em ordem alfabética e a nuvem desenha no máximo 60 palavras")
    func tiesAndLimit() {
        let words = (0..<80).map { WeightedWord(word: "p\($0)", weight: 1) }
        let sizes = WordCloudLayout.sizes(words.reversed())
        #expect(sizes.count == 60)
        #expect(sizes.first?.word == "p0")
    }
}
