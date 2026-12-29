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
        let exactSum = ExactSum(sorted: sorted)
        sum = exactSum.value
        guard sum.isFinite else { return nil }
        let average = exactSum.divided(by: Double(count))
        guard average.isFinite else { return nil }
        mean = average
        if count == 1 {
            standardDeviation = nil
            return
        }
        // Quando a média real cai entre dois `Double` vizinhos (`1e16` e `1e16 + 2`), medir a distância a partir de um pivô da própria
        // amostra evita que o arredondamento da média distorça os desvios. Só desloca quando o intervalo até o pivô cabe num `Double`.
        let pivot = (last - sorted[middle]).isFinite && (sorted[middle] - first).isFinite ? sorted[middle] : 0
        let diffs: [Double]
        if pivot == 0 {
            diffs = sorted.map { $0 - average }
        } else {
            var highs: [Double] = []
            var lows: [Double] = []
            highs.reserveCapacity(count)
            lows.reserveCapacity(count)
            for number in sorted {
                let (hi, lo) = ExactSum.twoSum(number, -pivot)
                highs.append(hi)
                lows.append(lo)
            }
            // `highs` segue ordenado, então intercalar extremos evita overflow mesmo em amplitudes grandes.
            var shifted = ExactSum(sorted: highs)
            for lo in lows { shifted.add(lo) }
            let delta = shifted.divided(by: Double(count))
            diffs = zip(highs, lows).map { hi, lo in
                let (head, tail) = ExactSum.twoSum(hi, -delta)
                return head + (tail + lo)
            }
        }
        // Em relação à maior distância da média: ao quadrado, números minúsculos virariam 0 e enormes estourariam.
        let spread = diffs.reduce(0) { max($0, abs($1)) }
        if spread == 0 {
            standardDeviation = 0
        } else {
            var squares = ExactSum()
            for diff in diffs {
                let ratio = diff / spread
                squares.add(ratio * ratio)
            }
            let deviation = spread * (squares.value / Double(count - 1)).squareRoot()
            standardDeviation = deviation.isFinite ? deviation : nil
        }
    }
}

/// Soma exata de números em ponto flutuante (expansão de Shewchuk): preserva todos os bits perdidos em cada soma para que
/// `[-1e200, 1, 1e200]` e `[1e16, 1e16 + 2]` não sofram cancelamento catastrófico.
struct ExactSum {
    private var partials: [Double] = []
    private var overflowed = false

    init() {}

    /// Intercala extremos de sinais opostos no vetor ordenado para evitar overflow intermediário em `[-1e308, -1e308, 1e308, 1e308]`.
    init(sorted: [Double]) {
        var left = 0
        var right = sorted.count - 1
        while left <= right {
            if (partials.last ?? 0) > 0 {
                add(sorted[left])
                left += 1
            } else {
                add(sorted[right])
                right -= 1
            }
        }
    }

    static func twoSum(_ a: Double, _ b: Double) -> (hi: Double, lo: Double) {
        let hi = a + b
        let bVirtual = hi - a
        let aVirtual = hi - bVirtual
        let lo = (a - aVirtual) + (b - bVirtual)
        return (hi, lo)
    }

    mutating func add(_ value: Double) {
        guard !overflowed else { return }
        guard value.isFinite else {
            overflowed = true
            return
        }
        var x = value
        var write = 0
        for index in 0..<partials.count {
            var y = partials[index]
            if abs(x) < abs(y) { swap(&x, &y) }
            let hi = x + y
            guard hi.isFinite else {
                overflowed = true
                return
            }
            let lo = y - (hi - x)
            if lo != 0 {
                partials[write] = lo
                write += 1
            }
            x = hi
        }
        partials.removeLast(partials.count - write)
        if x != 0 { partials.append(x) }
    }

    var value: Double {
        guard !overflowed else { return .infinity }
        guard let last = partials.last else { return 0 }
        var total = last
        var index = partials.count - 1
        while index > 0 {
            index -= 1
            let partial = partials[index]
            let next = total + partial
            guard next.isFinite else { return .infinity }
            let remainder = partial - (next - total)
            total = next
            if remainder != 0 {
                if index > 0, (remainder > 0 && partials[index - 1] > 0) || (remainder < 0 && partials[index - 1] < 0) {
                    let adjusted = remainder * 2
                    let nudged = total + adjusted
                    if nudged - total == adjusted { total = nudged }
                }
                break
            }
        }
        return total
    }

    func divided(by divisor: Double) -> Double {
        guard !overflowed else { return .infinity }
        var scaled = ExactSum()
        for partial in partials { scaled.add(partial / divisor) }
        return scaled.value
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
