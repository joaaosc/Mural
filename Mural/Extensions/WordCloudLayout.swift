import Foundation
import MuralExtensions

/// Conta do desenho da nuvem, separada da view para poder ser testada.
enum WordCloudLayout {
    struct Sized: Identifiable, Equatable {
        let word: String
        let size: CGFloat
        var id: String { word }
    }

    static let fontSizes: ClosedRange<CGFloat> = 12...44

    /// O contrato aceita pesos de 1 a 1 000 000 em qualquer ordem: confiar no primeiro como máximo dava fontes de milhões de
    /// pontos e congelava o app. O host ordena, acha o máximo real e prende o tamanho numa faixa fixa.
    static func sizes(_ words: [WeightedWord]) -> [Sized] {
        let maximum = CGFloat(max(1, words.map(\.weight).max() ?? 1))
        return ordered(words).prefix(60).map { word in
            let fraction = min(max(CGFloat(word.weight) / maximum, 0), 1)
            return Sized(word: word.word, size: fontSizes.lowerBound + (fontSizes.upperBound - fontSizes.lowerBound) * fraction)
        }
    }

    static func ordered(_ words: [WeightedWord]) -> [WeightedWord] {
        words.sorted { $0.weight == $1.weight ? $0.word < $1.word : $0.weight > $1.weight }
    }
}
