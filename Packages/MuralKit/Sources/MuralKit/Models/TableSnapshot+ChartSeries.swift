import Foundation
import NumberKit

/// O que cada tipo de gráfico aceita. O editor, o desenho e a gravação perguntam aqui, para não discordarem.
extension TableSnapshot.Chart {
    /// Mais séries que isto não se distinguem pela cor nem pelo símbolo.
    public static let maximumSeries = 6

    public var allowsSeveralValues: Bool { [.bar, .line, .area, .scatter].contains(kind) }
    public var allowsStacking: Bool { [.bar, .area].contains(kind) && values.count > 1 }
    public var allowsOrder: Bool { kind == .bar }
    public var allowsErrors: Bool { [.bar, .line, .scatter].contains(kind) && (stacking == nil || !allowsStacking) }
    /// Só quando X também é medida: numa lista de nomes, a curva dependeria da ordem das linhas.
    public var allowsTrend: Bool { kind == .scatter }
    /// Barras e áreas se leem pelo tamanho desde o zero, que uma escala logarítmica não tem.
    public var allowsLogarithm: Bool { [.line, .scatter].contains(kind) }
    public var allowsVerticalLimits: Bool { kind != .pie && kind != .histogram && !(allowsStacking && stacking == .percent) }
    public var allowsReference: Bool { kind != .pie }

    /// Se é mais que o gráfico simples de uma coluna.
    public var isExtended: Bool { needsExtendedFormat }

    /// Se a coluna entra no desenho: como valor, eixo ou margem de erro.
    public func uses(_ column: Int) -> Bool {
        values.contains(column) || category == column || errors?.contains { $0.key == column || $0.value == column } == true
    }

    /// Sem as escolhas que este tipo não usa: quem volta para barras simples volta a um mural que as versões antigas abrem.
    public func cleaned() -> Self {
        var chart = self
        if !allowsSeveralValues { chart.values = Array(values.prefix(1)) }
        if !chart.allowsStacking { chart.stacking = nil }
        if !allowsOrder { chart.order = nil }
        if !allowsTrend {
            chart.trend = nil
            chart.horizontalAxis = nil
            chart.overlay = nil
        }
        chart.errors = chart.allowsErrors ? errors?.filter { chart.values.contains($0.key) } : nil
        if chart.errors?.isEmpty == true { chart.errors = nil }
        if !chart.allowsVerticalLimits { chart.verticalAxis = nil }
        if !allowsLogarithm { chart.verticalAxis?.isLogarithmic = false }
        if chart.verticalAxis == Axis() { chart.verticalAxis = nil }
        if chart.horizontalAxis == Axis() { chart.horizontalAxis = nil }
        if !allowsReference { chart.reference = nil }
        return chart
    }
}

extension TableSnapshot {
    public struct SeriesPoint: Identifiable, Equatable, Sendable {
        /// A linha da tabela.
        public let id: Int
        public let column: Int
        public let label: String
        public let date: Date?
        /// O X medido da dispersão; nos outros tipos, o número da linha.
        public let x: Double
        /// Em porcentagem empilhada, a parte da linha, de 0 a 1.
        public let value: Double
        /// As pontas da margem de erro; iguais ao valor quando não há margem.
        public let low: Double
        public let high: Double

        /// A posição no eixo das categorias.
        public var key: String { String(id) }
        public var series: String { String(column) }
    }

    public struct ChartSeries: Identifiable, Equatable, Sendable {
        /// A coluna da tabela.
        public let id: Int
        public let points: [SeriesPoint]
        public let trend: Result<NumberKit.Trend, NumberKit.Trend.Failure>?
    }

    public struct Bin: Identifiable, Equatable, Sendable {
        public let lower: Double
        public let upper: Double
        public var count: Int
        public var id: Double { lower }
    }

    /// Tudo o que o gráfico completo desenha e o que ficou fora dele.
    public struct ChartData: Equatable, Sendable {
        public var series: [ChartSeries] = []
        /// As linhas com algum ponto, na ordem do eixo das categorias.
        public var categories: [SeriesPoint] = []
        public var bins: [Bin] = []
        /// `nil` deixa o eixo com o sistema.
        public var verticalDomain: ClosedRange<Double>?
        public var horizontalDomain: ClosedRange<Double>?
        /// Linhas em que falta o número de alguma série, o X ou a data.
        public var omittedRows = 0
        /// Valores sem lugar numa escala logarítmica ou numa soma em porcentagem.
        public var omittedValues = 0
        /// Colunas além do máximo de séries.
        public var omittedColumns = 0
        /// Pontos desenhados além dos limites escolhidos.
        public var outside = 0

        public var isEmpty: Bool { series.allSatisfy(\.points.isEmpty) && bins.isEmpty }
    }

    public func usesDates(_ chart: Chart) -> Bool {
        [.line, .area].contains(chart.kind) && chart.category.map { columns[$0].kind == .date } == true
    }

    public func chartData(_ chart: Chart, locale: Locale = .autoupdatingCurrent) -> ChartData {
        // O que veio gravado pode ter escolhas de outro tipo de gráfico.
        let chart = chart.cleaned()
        var data = ChartData()
        guard let first = chart.values.first else { return data }
        if chart.kind == .histogram {
            let numbers = rows.compactMap { $0[first].number }
            data.omittedRows = rows.count - numbers.count
            data.bins = Self.bins(of: numbers)
            return data
        }
        let shown = Array(chart.values.prefix(Chart.maximumSeries))
        data.omittedColumns = chart.values.count - shown.count
        let isPercent = chart.stacking == .percent
        let usesLogOfX = chart.horizontalAxis?.isLogarithmic == true
        let usesLogOfY = chart.verticalAxis?.isLogarithmic == true
        let isTimeline = usesDates(chart)

        var points = Array(repeating: [SeriesPoint](), count: shown.count)
        for row in rows.indices {
            let cell = chart.category.map { rows[row][$0] }
            var date: Date?
            var x = Double(row + 1)
            if isTimeline {
                guard case .date(let day) = cell else {
                    data.omittedRows += 1
                    continue
                }
                date = day
            } else if chart.kind == .scatter, let cell {
                guard let number = cell.number else {
                    data.omittedRows += 1
                    continue
                }
                x = number
            }
            let numbers = shown.map { rows[row][$0].number }
            if numbers.contains(nil) { data.omittedRows += 1 }
            if usesLogOfX, x <= 0 {
                data.omittedValues += numbers.count { $0 != nil }
                continue
            }
            // O total é o da linha inteira, também com as colunas que passaram do máximo de séries.
            // Em magnitudes extremas (`1e308`), a soma direta transborda para infinito: reescalona pelo maior valor da linha.
            let percentScale: Double
            let total: Double
            if isPercent {
                let positives = chart.values.compactMap { rows[row][$0].number }.filter { $0 > 0 }
                let rawTotal = positives.reduce(0, +)
                if rawTotal.isNormal || positives.isEmpty {
                    percentScale = 1
                    total = rawTotal
                } else {
                    percentScale = positives.max() ?? 1
                    total = positives.reduce(0) { $0 + $1 / percentScale }
                }
            } else {
                percentScale = 1
                total = 1
            }
            let text = chart.category.map { self.text(row: row, column: $0, locale: locale) } ?? ""
            let label = text.isEmpty ? (row + 1).formatted(.number.locale(locale)) : text
            for (index, number) in numbers.enumerated() {
                guard let number else { continue }
                guard number > 0 || !(usesLogOfY || isPercent) else {
                    // Zero num empilhado em porcentagem é uma parte vazia, e não um valor escondido.
                    if usesLogOfY || number < 0 { data.omittedValues += 1 }
                    continue
                }
                let margin = abs(chart.errors?[shown[index]].flatMap { rows[row][$0].number } ?? 0)
                // Numa escala logarítmica a ponta de baixo pode não existir: fica só a de cima.
                let low = usesLogOfY && number - margin <= 0 ? number : number - margin
                let scaledValue = (number / percentScale) / total
                let scaledLow = (low / percentScale) / total
                let scaledHigh = ((number + margin) / percentScale) / total
                guard scaledValue.isFinite else {
                    data.omittedValues += 1
                    continue
                }
                points[index].append(
                    SeriesPoint(
                        id: row, column: shown[index], label: label, date: date, x: x, value: scaledValue,
                        low: scaledLow.isFinite ? scaledLow : scaledValue, high: scaledHigh.isFinite ? scaledHigh : scaledValue))
            }
        }
        if isTimeline { points = points.map { $0.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) } } }
        data.series = zip(shown, points).map { column, points in
            ChartSeries(id: column, points: points, trend: chart.trend.map { Self.trend($0, of: points) })
        }
        data.categories = Self.categories(points, order: chart.order)

        let all = points.flatMap(\.self)
        // Empilhado, a altura é a da linha inteira, e não a de cada parte.
        let heights = chart.stacking == nil ? all.map { ($0.low, $0.high) } : Self.stackHeights(all)
        let horizontal = Self.domain(chart.horizontalAxis, low: all.map(\.x).min(), high: all.map(\.x).max(), includesZero: false)
        let vertical = Self.domain(
            chart.verticalAxis, low: heights.map(\.0).min(), high: heights.map(\.1).max(),
            includesZero: [.bar, .area].contains(chart.kind))
        data.horizontalDomain = horizontal
        data.verticalDomain = vertical
        if chart.stacking == nil {
            data.outside = all.count { horizontal?.contains($0.x) == false || vertical?.contains($0.value) == false }
        } else if let vertical {
            data.outside = heights.count { !vertical.contains($0.0) || !vertical.contains($0.1) }
        }
        return data
    }

    /// Uma ordem só para todas as séries: a do total da linha.
    private static func categories(_ points: [[SeriesPoint]], order: Chart.Order?) -> [SeriesPoint] {
        var first: [Int: SeriesPoint] = [:]
        var totals: [Int: Double] = [:]
        for point in points.joined() {
            first[point.id] = first[point.id] ?? point
            totals[point.id, default: 0] += point.value
        }
        let rows = first.values.sorted { $0.id < $1.id }
        guard let order else { return rows }
        // Em caso de empate, a ordem da tabela.
        return rows.sorted {
            let (left, right) = (totals[$0.id] ?? 0, totals[$1.id] ?? 0)
            guard left != right else { return $0.id < $1.id }
            return order == .ascending ? left < right : left > right
        }
    }

    /// O fundo e o topo de cada pilha: positivos sobem do zero e negativos descem dele.
    private static func stackHeights(_ points: [SeriesPoint]) -> [(Double, Double)] {
        Dictionary(grouping: points, by: \.id).values.map { row in
            (row.reduce(0) { $0 + min(0, $1.value) }, row.reduce(0) { $0 + max(0, $1.value) })
        }
    }

    /// Os limites do eixo: os escolhidos e, no lado sem escolha, os dos dados com uma folga. `nil` sem nenhuma escolha.
    private static func domain(_ axis: Chart.Axis?, low: Double?, high: Double?, includesZero: Bool) -> ClosedRange<Double>? {
        guard let axis, let low, let high else { return nil }
        if axis.isLogarithmic {
            // De potência a potência de 10. O sistema tentaria incluir o zero, que esta escala não tem.
            // O editor desenha a prévia antes de recusar um limite: zero e negativo não têm lugar nesta escala.
            let lower = axis.minimum.flatMap { $0 > 0 ? $0 : nil } ?? pow(10, log10(low).rounded(.down))
            let upper = axis.maximum.flatMap { $0 > 0 ? $0 : nil } ?? pow(10, log10(high).rounded(.up))
            guard lower > 0, (lower * 10).isFinite else { return nil }
            return lower...(upper > lower && upper.isFinite ? upper : lower * 10)
        }
        // A barra cortada na base mentiria sobre o tamanho dela.
        let bottom = includesZero ? min(0, low) : low
        let top = includesZero ? max(0, high) : high
        let slack = max(0, top - bottom) * 0.05
        let lower = axis.minimum.map { includesZero ? min(0, $0) : $0 } ?? (bottom == 0 && includesZero ? 0 : bottom - slack)
        let upper = axis.maximum.map { includesZero ? max(0, $0) : $0 } ?? (top == 0 && includesZero ? 0 : top + slack)
        // O limite escolhido pode ficar além de todos os dados.
        if upper > lower { return lower...upper }
        return axis.minimum == nil ? (upper - max(1, abs(upper) * 0.1))...upper : lower...(lower + max(1, abs(lower) * 0.1))
    }

    /// Faixas de largura redonda (1, 2, 2,5 ou 5 × 10ⁿ), tantas quantas a regra de Sturges pede. A última inclui o próprio fim.
    static func bins(of numbers: [Double]) -> [Bin] {
        guard let low = numbers.min(), let high = numbers.max() else { return [] }
        let wanted = (log2(Double(numbers.count)).rounded(.up) + 1)
        let raw = high / wanted - low / wanted
        let exponent = log10(raw).rounded(.down)
        let (scale, isFraction) = (pow(10, abs(exponent)), exponent < 0)
        // Dividir por 10ⁿ inteiro: `3 × 0,1` daria uma divisa em 0,30000000000000004, e o valor 0,3 cairia na faixa errada.
        let sized = { (number: Double) in isFraction ? number / scale : number * scale }
        let multiple = [1, 2, 2.5, 5, 10].first { sized($0) >= raw * (1 - 1e-9) } ?? 10
        let step = sized(multiple)
        // `0,3 ÷ 0,1` dá 2,9999…: sem conferir com a divisa, sobraria uma faixa vazia antes do menor valor.
        let edge = { (number: Double) in
            let place = (number / step).rounded(.down)
            return sized((place + 1) * multiple) <= number ? place + 1 : place
        }
        let start = edge(low)
        let count = edge(high) - start + 1
        let lowerEdge = sized(start * multiple)
        let upperEdge = sized((start + count) * multiple)
        // Valores iguais, ou tão grandes e próximos que a largura some no arredondamento ou estoura o maior Double: uma faixa finita com todos.
        guard step.isNormal, (1...100).contains(count), lowerEdge.isFinite, upperEdge.isFinite,
            sized((start + 1) * multiple) > lowerEdge
        else {
            let half = max(0.5, abs(low) * 1e-9)
            var lower = low - half
            var upper = high + half
            if !upper.isFinite {
                upper = high
                let span = max(1, abs(low) * 1e-9)
                lower = min(lower, high - span)
            }
            if !lower.isFinite {
                lower = low
                let span = max(1, abs(high) * 1e-9)
                upper = max(upper, low + span)
            }
            guard lower.isFinite, upper.isFinite, lower < upper else { return [] }
            return [Bin(lower: lower, upper: upper, count: numbers.count)]
        }
        var bins = (0..<Int(count)).map { index in
            let place = start + Double(index)
            return Bin(lower: sized(place * multiple), upper: sized((place + 1) * multiple), count: 0)
        }
        // O maior valor em cima de uma divisa abriria uma faixa só para ele.
        if bins.count > 1, let last = bins.last, high <= last.lower { bins.removeLast() }
        for number in numbers {
            var index = min(bins.count - 1, max(0, Int(edge(number) - start)))
            // A divisão também arredonda para cima.
            if index > 0, number < bins[index].lower { index -= 1 }
            bins[index].count += 1
        }
        return bins
    }

    private static func trend(_ kind: Chart.Trend, of points: [SeriesPoint]) -> Result<NumberKit.Trend, NumberKit.Trend.Failure> {
        let model: NumberKit.Trend.Model =
            switch kind {
            case .linear: .polynomial(degree: 1)
            case .quadratic: .polynomial(degree: 2)
            case .cubic: .polynomial(degree: 3)
            case .quartic: .polynomial(degree: 4)
            case .exponential: .exponential
            case .power: .power
            case .logarithmic: .logarithmic
            }
        do throws(NumberKit.Trend.Failure) {
            return .success(try NumberKit.Trend(model, points: points.map { ($0.x, $0.value) }))
        } catch {
            return .failure(error)
        }
    }
}
