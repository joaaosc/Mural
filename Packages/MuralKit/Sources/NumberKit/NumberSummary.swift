import Foundation

/// Soma, média e as outras medidas de uma coluna. `nil` sem nenhum número (uma coluna vazia não tem média zero) ou quando a soma não cabe
/// num número.
public struct NumberSummary: Hashable, Sendable {
    public let count: Int
    public let sum: Double
    public let mean: Double
    public let median: Double
    public let minimum: Double
    public let maximum: Double
    /// Da amostra (divide por n − 1), como `DESVPAD.A` do Excel; `nil` com um número só.
    public let standardDeviation: Double?

    public init?(_ numbers: [Double]) {
        let sorted = numbers.filter(\.isFinite).sorted()
        guard let first = sorted.first, let last = sorted.last else { return nil }
        count = sorted.count
        minimum = first
        maximum = last
        let middle = count / 2
        // Metade de cada um antes de somar: dois números enormes não estouram.
        median = count.isMultiple(of: 2) ? sorted[middle - 1] / 2 + sorted[middle] / 2 : sorted[middle]
        sum = compensatedSum(sorted)
        let rough = sum / Double(count)
        let average = rough + compensatedSum(sorted.map { $0 - rough }) / Double(count)
        guard average.isFinite else { return nil }
        mean = average
        // Em relação à maior distância da média: ao quadrado, números minúsculos virariam 0 e enormes estourariam.
        let spread = max(last - average, average - first)
        let squares = compensatedSum(sorted.map { (($0 - average) / spread) * (($0 - average) / spread) })
        standardDeviation = count == 1 ? nil : spread == 0 ? 0 : spread * (squares / Double(count - 1)).squareRoot()
    }
}

/// Soma que guarda o que cada parcela perde no arredondamento (Neumaier): `1e16 + 1 − 1e16` dá 1, e não 0.
func compensatedSum(_ numbers: [Double]) -> Double {
    var sum = 0.0
    var lost = 0.0
    for number in numbers {
        let next = sum + number
        lost += abs(sum) >= abs(number) ? (sum - next) + number : (number - next) + sum
        sum = next
    }
    return lost.isFinite ? sum + lost : sum
}
