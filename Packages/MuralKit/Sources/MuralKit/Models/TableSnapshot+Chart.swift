import Foundation

/// O gráfico de uma tabela: a sugestão pelos dados e os pontos que o desenho usa. A tabela nunca muda por causa do gráfico.
extension TableSnapshot {
    /// As colunas que podem ser desenhadas: as de números.
    public var chartValueColumns: [Int] { columns.indices.filter { columns[$0].kind == .number } }

    /// O gráfico que o cartão mostra; `nil` quando ele mostra a tabela.
    public var shownChart: Chart? { showsChart ? chart : nil }

    /// Um gráfico para começar: a primeira coluna de números, pelos nomes ou datas ao lado dela. Datas pedem linha; partes que somam
    /// 100 % pedem pizza; o resto, barras. `nil` sem nenhum número para desenhar.
    public func suggestedChart() -> Chart? {
        guard let value = chartValueColumns.first(where: { column in rows.contains { $0[column].number != nil } }) else { return nil }
        let category = columns.indices.first { columns[$0].kind != .number } ?? columns.indices.first { $0 != value }
        var chart = Chart(kind: .bar, category: category, values: [value], unit: suggestedUnit(of: value))
        let numbers = rows.compactMap { $0[value].number }
        if let category, columns[category].kind == .date {
            chart.kind = .line
        } else if columns[value].format?.style == .percent, (2...Self.maximumSlices).contains(numbers.count),
            numbers.allSatisfy({ $0 > 0 }),
            abs(numbers.reduce(0, +) - 1) < 0.005
        {
            chart.kind = .pie
        }
        return chart
    }

    /// A unidade que a própria tabela diz: a moeda da coluna ou o que está entre parênteses no fim do nome, como em "Valor (R$)".
    public func suggestedUnit(of column: Int, locale: Locale = .autoupdatingCurrent) -> String? {
        let name = columns[column].name.trimmingCharacters(in: .whitespaces)
        if name.hasSuffix(")"), let open = name.lastIndex(of: "(") {
            let unit = name[name.index(after: open)...].dropLast().trimmingCharacters(in: .whitespaces)
            if (1...12).contains(unit.count) { return unit }
        }
        guard columns[column].format?.style == .currency, let code = columns[column].format?.currencyCode else { return nil }
        var components = Locale.Components(locale: locale)
        components.currency = Locale.Currency(code)
        return Locale(components: components).currencySymbol
    }

    // MARK: Pontos

    public struct ChartPoint: Identifiable, Equatable, Sendable {
        /// O lugar da linha na tabela: dois meses com o mesmo nome continuam dois pontos.
        public let id: Int
        public let label: String
        /// Só quando a coluna das categorias é de datas.
        public let date: Date?
        public let value: Double

        /// A posição no eixo das categorias.
        public var key: String { String(id) }
    }

    /// Linha sobre uma coluna de datas: o eixo é o tempo, e não a ordem da tabela.
    public func usesTimeAxis(_ chart: Chart) -> Bool { chart.kind == .line && chart.category.map { columns[$0].kind == .date } == true }

    /// Os pontos na ordem da tabela (ou das datas, na linha do tempo), sem as linhas em que não há número ou, na linha do tempo, data
    /// (`omitted` diz quantas): a célula vazia não vira zero.
    public func chartPoints(
        _ chart: Chart, locale: Locale = .autoupdatingCurrent
    ) -> (points: [ChartPoint], omitted: Int) {
        guard let column = chart.values.first else { return ([], rows.count) }
        let isTimeline = usesTimeAxis(chart)
        var points = rows.indices.compactMap { row -> ChartPoint? in
            guard let value = rows[row][column].number else { return nil }
            let date: Date? = if let category = chart.category, case .date(let date) = rows[row][category] { date } else { nil }
            guard date != nil || !isTimeline else { return nil }
            let label = chart.category.map { text(row: row, column: $0, locale: locale) } ?? ""
            return ChartPoint(id: row, label: label.isEmpty ? (row + 1).formatted(.number.locale(locale)) : label, date: date, value: value)
        }
        if isTimeline { points.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) } }
        return (points, rows.count - points.count)
    }

    /// Mais fatias que isto não se distinguem: as menores viram uma só.
    public static let maximumSlices = 6

    public struct Slices: Equatable, Sendable {
        public var slices: [ChartPoint]
        /// Pesos normalizados pelo maior valor positivo (`<= 1` por ponto original), sempre finitos para evitar transbordo em `Double`.
        public var weights: [Double]
        /// Quantos pontos a última fatia soma; 0 quando cada ponto tem a sua.
        public var grouped = 0
        /// Pontos de valor zero ou negativo, que uma pizza não mostra.
        public var omitted = 0
        public var total: Double { slices.reduce(0) { $0 + $1.value } }
        /// Soma dos pesos normalizados, sempre finita e positiva quando há fatias.
        public var totalWeight: Double { weights.reduce(0, +) }

        public init(slices: [ChartPoint], weights: [Double]? = nil, grouped: Int = 0, omitted: Int = 0) {
            self.slices = slices
            self.weights = weights ?? Self.normalizedWeights(of: slices.map(\.value))
            self.grouped = grouped
            self.omitted = omitted
        }

        /// Fração exata (`0...1`) da fatia `index`, imune a transbordo de `Double` na soma dos valores originais.
        public func share(at index: Int) -> Double {
            guard weights.indices.contains(index) else { return 0 }
            let sum = totalWeight
            guard sum > 0, sum.isFinite else { return 0 }
            return weights[index] / sum
        }

        /// Peso normalizado da fatia `index` para desenho no `SectorMark`.
        public func weight(at index: Int) -> Double {
            guard weights.indices.contains(index) else { return 0 }
            return weights[index]
        }

        fileprivate static func normalizedWeights(of values: [Double]) -> [Double] {
            guard let scale = values.filter({ $0.isFinite && $0 > 0 }).max(), scale > 0 else {
                return Array(repeating: 0, count: values.count)
            }
            return values.map { value in value.isFinite && value > 0 ? value / scale : 0 }
        }
    }

    /// As fatias da pizza, na ordem da tabela, com as menores somadas no fim. `other` é o nome dessa soma.
    /// Os pesos são normalizados pelo maior valor antes de somar e agrupar, evitando que valores extremos produzam `Double.infinity`.
    public static func slices(of points: [ChartPoint], other: String) -> Slices {
        let positive = points.filter { $0.value.isFinite && $0.value > 0 }
        guard let scale = positive.map(\.value).max(), scale > 0 else {
            return Slices(slices: [], weights: [], omitted: points.count)
        }
        let omitted = points.count - positive.count
        guard positive.count > maximumSlices else {
            let weights = positive.map { $0.value / scale }
            return Slices(slices: positive, weights: weights, omitted: omitted)
        }
        let largest = Set(positive.sorted { $0.value > $1.value }.prefix(maximumSlices - 1).map(\.id))
        let kept = positive.filter { largest.contains($0.id) }
        let rest = positive.filter { !largest.contains($0.id) }
        let groupedWeight = rest.reduce(0.0) { $0 + $1.value / scale }
        let rawRestSum = rest.reduce(0.0) { $0 + $1.value }
        let groupedValue = rawRestSum.isFinite ? rawRestSum : Double.greatestFiniteMagnitude
        var slices = kept
        slices.append(ChartPoint(id: -1, label: other, date: nil, value: groupedValue))
        var weights = kept.map { $0.value / scale }
        weights.append(groupedWeight)
        return Slices(slices: slices, weights: weights, grouped: rest.count, omitted: omitted)
    }
}

extension TableSnapshot.Value {
    public var number: Double? { if case .number(let number) = self { number } else { nil } }
}
