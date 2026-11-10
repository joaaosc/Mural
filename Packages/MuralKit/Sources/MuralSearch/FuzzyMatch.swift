import Foundation

/// Busca aproximada para o Abrir Rápido: cada letra da consulta tem de aparecer no texto, na mesma ordem mas não
/// necessariamente coladas ("nm" acha "Novo Mural"), sem diferenciar maiúsculas, acentos nem largura. Letra no começo de uma
/// palavra vale mais, letras seguidas valem mais, e pular letras custa pouco: o melhor alinhamento é achado por programação
/// dinâmica (O(letras da consulta × letras do texto)), então a escolha não depende da ordem em que a varredura cai.
///
/// Consulta com várias palavras ("mural novo") exige que CADA palavra case, em qualquer ordem, e soma as notas.
public struct FuzzyMatch: Equatable, Sendable {
    /// Maior é melhor; só serve para comparar resultados da mesma consulta.
    public var score: Int
    /// Posições (em `Character`, no texto original) das letras que casaram, em ordem crescente, para realçar na tela.
    public var positions: [Int]

    /// Só as primeiras letras do texto entram na comparação: um título tem poucas dezenas, e o teto mantém o custo de cada
    /// conta pequeno mesmo com um texto colado de 10 mil caracteres.
    public static let maximumCandidateLength = 256
    /// Palavra de consulta maior que isto não casa com nada (e custaria uma tabela grande).
    public static let maximumQueryLength = 64

    // Pesos. A nota de uma letra é a soma da base com os bônus; o que importa é a ordem entre eles: começo de palavra e letras
    // coladas pesam mais que qualquer salto.
    private static let base = 10
    private static let wordStartBonus = 12
    private static let textStartBonus = 10
    private static let consecutiveBonus = 8
    private static let gapPenalty = 1
    private static let leadingGapCap = 6
    private static let exactBonus = 20

    /// A consulta já normalizada em palavras.
    public struct Query: Equatable, Sendable {
        fileprivate let words: [[Character]]

        public init(_ text: String) {
            words = text.split(whereSeparator: \.isWhitespace).map { $0.map(FuzzyMatch.fold) }
        }

        public var isEmpty: Bool { words.isEmpty }
    }

    /// O texto já normalizado. Montá-lo custa uma passada; compará-lo com cada consulta nova, não: quem lista centenas de
    /// itens monta os candidatos uma vez e só refaz a comparação a cada tecla.
    public struct Candidate: Equatable, Sendable {
        fileprivate let folded: [Character]
        fileprivate let wordStart: [Bool]

        public init(_ text: String) {
            let characters = Array(text.prefix(FuzzyMatch.maximumCandidateLength))
            folded = characters.map(FuzzyMatch.fold)
            wordStart = characters.indices.map { index in
                guard index > 0 else { return true }
                let previous = characters[index - 1]
                // Depois de pontuação ou espaço, ou numa maiúscula que segue uma minúscula ("novoMural").
                return !(previous.isLetter || previous.isNumber) || (previous.isLowercase && characters[index].isUppercase)
            }
        }

        public func match(_ query: Query) -> FuzzyMatch? {
            guard !query.isEmpty else { return FuzzyMatch(score: 0, positions: []) }
            var total = 0
            var positions = Set<Int>()
            for word in query.words {
                guard let found = best(for: word) else { return nil }
                total += found.score
                positions.formUnion(found.positions)
            }
            // Entre dois textos com a mesma nota, o mais curto sobe: "Mural" antes de "Mural de viagem".
            return FuzzyMatch(score: total - folded.count / 8, positions: positions.sorted())
        }

        private func best(for word: [Character]) -> FuzzyMatch? {
            let count = word.count
            let length = folded.count
            guard count > 0, count <= FuzzyMatch.maximumQueryLength, length >= count else { return nil }
            // Recusa cedo o que nem é subsequência: é o caso comum numa lista grande, e custa uma passada só.
            var matched = 0
            for character in folded where matched < count && character == word[matched] { matched += 1 }
            guard matched == count else { return nil }

            let unreachable = Int.min / 2
            // `previous[j]`: a melhor nota com a letra anterior da consulta casada exatamente na posição `j`.
            var previous = [Int](repeating: unreachable, count: length)
            var current = previous
            var origin = [[Int]](repeating: [Int](repeating: -1, count: length), count: count)

            for j in 0..<length where folded[j] == word[0] {
                previous[j] = letterScore(at: j) - min(j, FuzzyMatch.leadingGapCap) * FuzzyMatch.gapPenalty
            }
            for i in 1..<count {
                // Maior `previous[k] + k * gap` entre os `k <= j - 2`: com o salto linear, escolher o melhor ponto de partida
                // vira uma conta incremental em vez de um laço dentro do laço.
                var running = unreachable
                var runningIndex = -1
                for j in 0..<length {
                    current[j] = unreachable
                    if j >= 2, previous[j - 2] > unreachable {
                        let candidate = previous[j - 2] + (j - 2) * FuzzyMatch.gapPenalty
                        if candidate > running {
                            running = candidate
                            runningIndex = j - 2
                        }
                    }
                    guard j >= i, folded[j] == word[i] else { continue }
                    var best = unreachable
                    var from = -1
                    if previous[j - 1] > unreachable {
                        best = previous[j - 1] + FuzzyMatch.consecutiveBonus
                        from = j - 1
                    }
                    if runningIndex >= 0, running - (j - 1) * FuzzyMatch.gapPenalty > best {
                        best = running - (j - 1) * FuzzyMatch.gapPenalty
                        from = runningIndex
                    }
                    if from >= 0 {
                        current[j] = best + letterScore(at: j)
                        origin[i][j] = from
                    }
                }
                swap(&previous, &current)
            }

            var end = -1
            var score = unreachable
            for j in 0..<length where previous[j] > score {
                score = previous[j]
                end = j
            }
            guard end >= 0 else { return nil }
            var positions = [Int](repeating: 0, count: count)
            var position = end
            for i in stride(from: count - 1, through: 0, by: -1) {
                positions[i] = position
                if i > 0 { position = origin[i][position] }
            }
            return FuzzyMatch(score: score + (count == length ? FuzzyMatch.exactBonus : 0), positions: positions)
        }

        private func letterScore(at index: Int) -> Int {
            FuzzyMatch.base + (wordStart[index] ? FuzzyMatch.wordStartBonus : 0) + (index == 0 ? FuzzyMatch.textStartBonus : 0)
        }
    }

    /// Atalho para uma comparação só (testes e usos avulsos).
    public static func match(_ query: String, in candidate: String) -> FuzzyMatch? {
        Candidate(candidate).match(Query(query))
    }

    /// Um candidato que casou: `index` é a posição dele na lista que foi passada.
    public struct Ranked: Equatable, Sendable {
        public var index: Int
        public var match: FuzzyMatch
    }

    /// Os candidatos que casam com a consulta, do melhor para o pior (nota igual mantém a ordem da lista), até `limit`. Consulta
    /// vazia devolve os primeiros `limit`, na ordem original e sem realce.
    public static func rank(_ candidates: [Candidate], query: Query, limit: Int) -> [Ranked] {
        guard limit > 0 else { return [] }
        if query.isEmpty {
            return candidates.indices.prefix(limit).map { Ranked(index: $0, match: FuzzyMatch(score: 0, positions: [])) }
        }
        var found: [Ranked] = []
        for (index, candidate) in candidates.enumerated() {
            if let match = candidate.match(query) { found.append(Ranked(index: index, match: match)) }
        }
        found.sort { $0.match.score != $1.match.score ? $0.match.score > $1.match.score : $0.index < $1.index }
        return Array(found.prefix(limit))
    }

    /// Minúscula e sem acento, letra por letra, para as posições do texto normalizado serem as do original. Caractere que a
    /// normalização expande ("ß" vira "ss") fica só com o primeiro: a posição continua certa e a letra extra não é buscável.
    fileprivate static func fold(_ character: Character) -> Character {
        if let ascii = character.asciiValue {
            return ascii >= 0x41 && ascii <= 0x5A ? Character(Unicode.Scalar(ascii + 0x20)) : character
        }
        let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded.first ?? character
    }
}
