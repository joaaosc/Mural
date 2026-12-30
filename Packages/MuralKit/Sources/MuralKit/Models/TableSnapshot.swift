import Foundation

/// O conteúdo de um cartão de tabela (`ItemKind.table`): uma cópia dos dados, que o cartão mostra como tabela ou como gráfico.
///
/// O gráfico é só uma escolha de desenho guardada ao lado dos dados (`chart`, `showsChart`): ir e voltar nunca muda uma célula. Tudo
/// mora no `board.json`, como o contato e o diagrama, para o desfazer, a cópia e a junção do iCloud valerem sem caso especial.
public struct TableSnapshot: Hashable, Sendable {
    public static let maximumRows = 2_000
    public static let maximumColumns = 50
    /// O mesmo teto do `BoardDiagram`: o registro do iCloud aceita perto de 1 MB, somando todos os campos do cartão.
    public static let maximumEncodedBytes = 850_000
    public static let maximumTextCharacters = 32_767

    public var columns: [Column]
    /// Uma lista por linha, sempre com `columns.count` células.
    public internal(set) var rows: [[Value]]
    /// O desenho escolhido para o gráfico; continua guardado quando o cartão volta a mostrar a tabela.
    public var chart: Chart?
    public var showsChart: Bool
    /// De onde a cópia veio; `nil` para o que foi colado.
    public var source: Source?
    /// Criada no mural, pequena e editável (`TableSnapshot+Native`). A que veio de uma planilha é só para ver.
    public private(set) var isNative: Bool

    /// Linhas curtas ganham células vazias e linhas longas ganham colunas sem nome: nenhuma célula fica de fora.
    public init(
        columns: [Column], rows: [[Value]], chart: Chart? = nil, showsChart: Bool = false, source: Source? = nil,
        isNative: Bool = false
    ) {
        let width = max(columns.count, rows.lazy.map(\.count).max() ?? 0)
        self.columns = columns + Array(repeating: Column(), count: width - columns.count)
        self.rows = rows.map { $0.count == width ? $0 : $0 + Array(repeating: .empty, count: width - $0.count) }
        self.chart = chart.flatMap { $0.fits(columnCount: width) ? $0 : nil }
        self.showsChart = showsChart && self.chart != nil
        self.source = source
        self.isNative = isNative
    }

    /// Só o tamanho e o cabeçalho: espalhar as 100 mil células a cada `Set` ou `Dictionary` de cartões custaria caro.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(columns)
        hasher.combine(rows.count)
        hasher.combine(rows.first)
    }
}

extension TableSnapshot {
    public enum Value: Hashable, Sendable {
        case empty
        case text(String)
        case number(Double)
        /// Data (e hora) de calendário, sem fuso: o instante é lido e escrito sempre em `TableSnapshot.calendar` (GMT), senão
        /// "31/01" viraria "30/01" ao abrir o mural em outro fuso.
        case date(Date)
    }

    public struct Column: Codable, Hashable, Sendable {
        /// O tipo da maioria das células; cada célula guarda o próprio valor, então um texto numa coluna de números continua texto.
        public enum Kind: String, Codable, Sendable {
            case text, number, date
        }

        public var name: String
        public var kind: Kind
        /// Como mostrar os números; `nil` fora das colunas de número.
        public var format: NumberFormat?

        public init(name: String = "", kind: Kind = .text, format: NumberFormat? = nil) {
            self.name = name
            self.kind = kind
            self.format = format
        }
    }

    public struct NumberFormat: Codable, Hashable, Sendable {
        public enum Style: String, Codable, Sendable {
            case decimal, percent, currency
        }

        public var style: Style
        /// Casas depois da vírgula; `nil` mostra as que o número tiver.
        public var decimals: Int?
        /// Separador de milhar; sem ele, o ano 2026 não vira "2.026".
        public var usesGrouping: Bool
        /// Código da moeda (BRL, USD…), só em `currency`.
        public var currencyCode: String?

        public init(style: Style = .decimal, decimals: Int? = nil, usesGrouping: Bool = false, currencyCode: String? = nil) {
            self.style = style
            self.decimals = decimals
            self.usesGrouping = usesGrouping
            self.currencyCode = currencyCode
        }
    }

    public struct Chart: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable, CaseIterable {
            case bar, line, pie
            case scatter, area, histogram
        }

        /// Como as séries de barras e áreas se somam; sem escolha, ficam lado a lado.
        public enum Stacking: String, Codable, Sendable, CaseIterable {
            case total, percent
        }

        public enum Order: String, Codable, Sendable, CaseIterable {
            case ascending, descending
        }

        public enum Trend: String, Codable, Sendable, CaseIterable {
            case linear, quadratic, cubic, quartic, exponential, power, logarithmic
        }

        public struct Axis: Codable, Hashable, Sendable {
            /// `nil` deixa o limite com o sistema.
            public var minimum: Double?
            public var maximum: Double?
            public var isLogarithmic: Bool

            public init(minimum: Double? = nil, maximum: Double? = nil, isLogarithmic: Bool = false) {
                self.minimum = minimum
                self.maximum = maximum
                self.isLogarithmic = isLogarithmic
            }

            var isValid: Bool {
                let limits = [minimum, maximum].compactMap(\.self)
                guard limits.allSatisfy({ $0.isFinite && ($0 > 0 || !isLogarithmic) }) else { return false }
                return limits.count < 2 || PlotSnapshot.Interval(minimum: limits[0], maximum: limits[1]).isValid
            }
        }

        /// Uma linha reta de comparação, como uma meta ou um valor de tabela.
        public struct Reference: Codable, Hashable, Sendable {
            public var value: Double
            public var label: String?

            public init(value: Double, label: String? = nil) {
                self.value = value
                self.label = label
            }
        }

        public var kind: Kind
        /// A coluna do eixo X (ou o nome das fatias); `nil` usa o número da linha.
        public var category: Int?
        public var values: [Int]
        public var title: String?
        public var unit: String?
        // Desde o formato 25. Opcionais, para um gráfico simples continuar gravando os mesmos bytes.
        public var stacking: Stacking?
        public var order: Order?
        public var trend: Trend?
        /// A coluna com a margem de erro de cada coluna de valores.
        public var errors: [Int: Int]?
        public var reference: Reference?
        /// Só na dispersão, em que X também é medida.
        public var horizontalAxis: Axis?
        public var verticalAxis: Axis?
        /// Funções desenhadas por cima dos pontos.
        public var overlay: PlotSnapshot?

        public init(kind: Kind, category: Int?, values: [Int], title: String? = nil, unit: String? = nil) {
            self.kind = kind
            self.category = category
            self.values = values
            self.title = title
            self.unit = unit
        }

        func fits(columnCount: Int) -> Bool {
            let errors = errors ?? [:]
            // Coluna repetida seriam duas séries iguais, uma por cima da outra.
            return !values.isEmpty && Set(values).count == values.count
                && (values + (category.map { [$0] } ?? []) + errors.keys + errors.values).allSatisfy { (0..<columnCount).contains($0) }
        }

        /// Se usa algo que o formato 24 não conhece: uma versão antiga do app perderia isso ao gravar o mural de novo.
        var needsExtendedFormat: Bool {
            switch kind {
            case .bar, .line, .pie: break
            case .scatter, .area, .histogram: return true
            }
            // Comparar com o gráfico simples inteiro: um campo novo entra na conta sem ninguém se lembrar dele aqui.
            return values.count > 1 || self != Chart(kind: kind, category: category, values: values, title: title, unit: unit)
        }

        /// Os textos e os números que vêm de fora; as colunas são conferidas em `fits`.
        public var isValid: Bool {
            (title?.count ?? 0) <= 1_000 && (unit?.count ?? 0) <= 100
                && reference.map { $0.value.isFinite && ($0.label?.count ?? 0) <= 100 } != false
                && horizontalAxis?.isValid != false && verticalAxis?.isValid != false && overlay?.isValid != false
        }
    }

    public struct Source: Codable, Hashable, Sendable {
        /// O arquivo de origem. O marcador de acesso e o caminho são só deste Mac, como no cartão de arquivo (`SharedFieldPolicy`).
        public var file: FileReferenceInfo
        /// A planilha lida, num arquivo com várias.
        public var sheet: String?
        public var readAt: Date

        public init(file: FileReferenceInfo, sheet: String? = nil, readAt: Date) {
            self.file = file
            self.sheet = sheet
            self.readAt = readAt
        }
    }
}

extension TableSnapshot {
    /// Se usa algo que o formato 24 não conhece e uma versão antiga do app perderia ao gravar.
    var needsExtendedFormat: Bool { isNative || chart?.needsExtendedFormat == true }
}

// MARK: Limites

extension TableSnapshot {
    /// A tabela que cabe nos limites e quanto ficou de fora, para quem importa avisar: nada é cortado em silêncio.
    public func fitted() -> (table: TableSnapshot, omittedRows: Int, omittedColumns: Int) {
        var table = self
        if columns.count > Self.maximumColumns {
            table = TableSnapshot(
                columns: Array(columns.prefix(Self.maximumColumns)), rows: rows.map { Array($0.prefix(Self.maximumColumns)) },
                chart: chart, showsChart: showsChart, source: source, isNative: isNative)
        }
        var header = table
        header.rows = []
        let encoder = JSONEncoder()
        var bytes = (try? encoder.encode(header).count) ?? 0
        var kept = 0
        for row in table.rows.prefix(Self.maximumRows) {
            bytes += ((try? encoder.encode(row).count) ?? Self.maximumEncodedBytes) + 1
            guard bytes <= Self.maximumEncodedBytes else { break }
            kept += 1
        }
        table.rows = Array(table.rows.prefix(kept))
        // Garante que o JSON final completo caiba no teto de bytes mesmo com escapes extremos, sem descartar linhas por outros motivos.
        while !table.rows.isEmpty, ((try? encoder.encode(table).count) ?? Int.max) > Self.maximumEncodedBytes {
            table.rows.removeLast()
        }
        return (table, rows.count - table.rows.count, columns.count - table.columns.count)
    }

    /// Se a tabela respeita os limites; quem recebe de fora (pacote, iCloud) recusa o cartão quando não.
    public var isValid: Bool {
        (1...Self.maximumColumns).contains(columns.count) && rows.count <= Self.maximumRows
            && columns.allSatisfy { $0.name.count <= Self.maximumTextCharacters }
            && rows.allSatisfy { $0.count == columns.count && $0.allSatisfy { Self.isValidCell($0, isNative: isNative) } }
            && (!isNative || rows.count <= Self.maximumNativeRows && columns.count <= Self.maximumNativeColumns)
            && (chart.map { $0.isValid && $0.fits(columnCount: columns.count) } ?? !showsChart)
            && (source.map { $0.file.displayName.count <= 255 && ($0.sheet?.count ?? 0) <= 255 } ?? true)
            && ((try? JSONEncoder().encode(self).count) ?? Int.max) <= Self.maximumEncodedBytes
    }

    private static func isValidCell(_ value: Value, isNative: Bool) -> Bool {
        switch value {
        case .empty: true
        case .text(let text): !isNative || text.count <= Self.maximumTextCharacters
        case .number(let number): number.isFinite
        case .date(let date): date.timeIntervalSinceReferenceDate.isFinite
        }
    }

    /// O aviso de que o gráfico não cabe numa tabela que já está no tamanho máximo.
    public static var chartTooLargeMessage: String {
        String(
            localized: "O gráfico não mudou: esta tabela já está no tamanho máximo de um cartão. Use um título menor.", bundle: #bundle,
            comment: "Aviso ao salvar um gráfico numa tabela que não tem mais espaço para ele")
    }
}

// MARK: Texto

extension TableSnapshot {
    /// O calendário das datas da tabela (ver `Value.date`).
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// O nome da coluna, ou a letra dela (A, B… AA), como nas planilhas, quando não tem nome.
    public func columnName(_ index: Int) -> String {
        guard columns.indices.contains(index), !columns[index].name.isEmpty else { return Self.letters(index) }
        return columns[index].name
    }

    public static func letters(_ index: Int) -> String {
        var rest = index + 1
        var letters = ""
        while rest > 0 {
            letters = String(UnicodeScalar(UInt8(65 + (rest - 1) % 26))) + letters
            rest = (rest - 1) / 26
        }
        return letters
    }

    /// A célula como a pessoa a lê, no idioma e na região do Mac.
    public func text(row: Int, column: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Self.text(rows[row][column], format: columns[column].format, locale: locale)
    }

    static func hasTime(_ date: Date) -> Bool { date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400) != 0 }

    public static func text(_ value: Value, format: NumberFormat? = nil, locale: Locale = .autoupdatingCurrent) -> String {
        switch value {
        case .empty: return ""
        case .text(let text): return text
        case .number(let number):
            let format = format ?? NumberFormat()
            // O número vem de arquivo ou do iCloud: fora desta faixa a formatação do sistema não aceita.
            let places = format.decimals.map { min(max($0, 0), 15) }.map { $0...$0 } ?? 0...10
            let grouping: NumberFormatStyleConfiguration.Grouping = format.usesGrouping ? .automatic : .never
            switch format.style {
            // Sem casas escolhidas, 1,6 × 10⁻¹⁹ apareceria como "0" e 6 × 10²³ como uma fila de zeros, que passa por código e não por número.
            case .decimal where format.decimals == nil && number != 0 && !(1e-6..<1e15).contains(abs(number)):
                return number.formatted(.number.notation(.scientific).precision(.significantDigits(1...15)).locale(locale))
            case .decimal: return number.formatted(.number.precision(.fractionLength(places)).grouping(grouping).locale(locale))
            case .percent: return number.formatted(.percent.precision(.fractionLength(places)).grouping(grouping).locale(locale))
            case .currency:
                return number.formatted(
                    .currency(code: format.currencyCode ?? "XXX").precision(.fractionLength(places)).grouping(grouping).locale(locale))
            }
        case .date(let date):
            return date.formatted(
                Date.FormatStyle(
                    date: .numeric, time: hasTime(date) ? .shortened : .omitted, locale: locale, calendar: calendar, timeZone: .gmt))
        }
    }
}

// MARK: JSON

extension TableSnapshot: Codable {
    private enum CodingKeys: String, CodingKey {
        case columns, rows, chart, showsChart, source, isNative
    }

    /// Um gráfico ilegível some sozinho; os dados continuam.
    ///
    /// O que passa dos limites, que o app nunca grava, é recusado ANTES de completar as linhas curtas: uma linha larga entre milhares de
    /// curtas faria um arquivo pequeno tomar a memória do Mac.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let columns = try container.decode([Column].self, forKey: .columns)
        let rows = try container.decode([[Value]].self, forKey: .rows)
        guard columns.count <= Self.maximumColumns, rows.count <= Self.maximumRows, rows.allSatisfy({ $0.count <= Self.maximumColumns })
        else {
            throw DecodingError.dataCorruptedError(forKey: .rows, in: container, debugDescription: "Tabela grande demais")
        }
        self.init(
            columns: columns, rows: rows,
            chart: try? container.decodeIfPresent(Chart.self, forKey: .chart),
            showsChart: try container.decodeIfPresent(Bool.self, forKey: .showsChart) ?? false,
            source: try container.decodeIfPresent(Source.self, forKey: .source),
            isNative: try container.decodeIfPresent(Bool.self, forKey: .isNative) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(columns, forKey: .columns)
        try container.encode(rows, forKey: .rows)
        try container.encodeIfPresent(chart, forKey: .chart)
        if showsChart { try container.encode(true, forKey: .showsChart) }
        try container.encodeIfPresent(source, forKey: .source)
        if isNative { try container.encode(true, forKey: .isNative) }
    }
}

/// Uma célula no JSON é o próprio valor (`null`, texto ou número); a data é `{"d": segundos}`, para não se confundir com um número.
extension TableSnapshot.Value: Codable {
    private enum CodingKeys: String, CodingKey {
        case date = "d"
    }

    /// Uma célula ilegível vira vazia: uma célula estranha não pode impedir o mural de abrir.
    public init(from decoder: any Decoder) throws {
        if let container = try? decoder.singleValueContainer() {
            if let number = try? container.decode(Double.self) {
                self = .number(number)
                return
            }
            if let text = try? container.decode(String.self) {
                self = .text(text)
                return
            }
        }
        let seconds = try? decoder.container(keyedBy: CodingKeys.self).decode(Double.self, forKey: .date)
        self = seconds.map { .date(Date(timeIntervalSinceReferenceDate: $0)) } ?? .empty
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .empty:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        case .text(let text):
            var container = encoder.singleValueContainer()
            try container.encode(text)
        // O JSON não tem infinito nem NaN, e um só derrubaria a gravação do mural inteiro.
        case .number(let number):
            var container = encoder.singleValueContainer()
            if number.isFinite { try container.encode(number) } else { try container.encodeNil() }
        case .date(let date):
            var container = encoder.container(keyedBy: CodingKeys.self)
            let seconds = date.timeIntervalSinceReferenceDate
            try container.encode(seconds.isFinite ? seconds : 0, forKey: .date)
        }
    }
}
