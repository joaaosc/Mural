import Foundation

public struct WordCounter: Sendable {
    public enum Failure: Error { case vocabularyLimit }
    private var counts: [String: Int] = [:]

    public init() {}

    public mutating func append(_ texts: [String]) throws {
        var additions: [String: Int] = [:]
        var exceeded = false
        for text in texts {
            text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, range, _, stop in
                let word = String(text[range]).lowercased()
                guard word.count > 1, word.utf8.count <= 256 else { return }
                if additions[word] == nil && additions.count >= 20_000 {
                    exceeded = true
                    stop.pointee = true
                    return
                }
                additions[word, default: 0] += 1
            }
        }
        guard !exceeded else { throw Failure.vocabularyLimit }
        for (word, count) in additions {
            guard counts[word] != nil || counts.count < 20_000 else { throw Failure.vocabularyLimit }
            counts[word, default: 0] += count
        }
    }

    public func result() -> [WeightedWord] {
        counts.map { WeightedWord(word: $0.key, weight: min($0.value, 1_000_000)) }
            .sorted { $0.weight == $1.weight ? $0.word < $1.word : $0.weight > $1.weight }
            .prefix(200).map { $0 }
    }
}
