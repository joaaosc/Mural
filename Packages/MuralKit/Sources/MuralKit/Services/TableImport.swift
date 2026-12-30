import Foundation

/// O que saiu de uma leitura: a tabela já dentro dos limites e quanto ficou de fora, para quem mostra avisar.
public struct TableImport: Equatable, Sendable {
    public var table: TableSnapshot
    /// O texto sozinho na primeira linha, acima do cabeçalho ("Vendas de 2026"): vira o título do cartão, não uma linha de dados.
    public var title: String?
    public var omittedRows = 0
    public var omittedColumns = 0
    /// A planilha tinha linhas ou colunas escondidas com dados, que não entram: quem mostra o mural não sabe que elas existem.
    public var omittedHidden = false
}

extension TableImport {
    /// Uma tabela que entra inteira, como a criada no mural.
    public init(table: TableSnapshot) { self.init(table: table, title: nil) }
}

public enum TableImportError: Error, Equatable, Sendable {
    case unreadable
    case tooLarge
    case empty
    /// A planilha contém células preenchidas apenas em linhas, colunas ou abas ocultas.
    case allHidden
    /// `.xls` antigo ou `.xlsx` com senha: os dois têm o mesmo começo e nenhum pode ser lido aqui.
    case protectedOrLegacy
    /// Documento do Numbers, que só o próprio Numbers lê.
    case numbersDocument
}

/// Transforma células lidas (texto tabulado, CSV ou planilha) numa `TableSnapshot`: acha o título e o cabeçalho, decide o tipo de cada
/// coluna e aplica os limites. A regra é nunca perder nem inventar: na dúvida, a célula fica como o texto que a pessoa via.
struct TableBuilder {
    struct Cell {
        var value: TableSnapshot.Value
        var format: TableSnapshot.NumberFormat?
        /// Como a célula aparecia na origem; é o que fica quando ela não combina com o tipo da coluna.
        var text: String
    }

    /// Só as células preenchidas de uma linha, em ordem de coluna.
    typealias Row = [(column: Int, cell: Cell)]

    /// Folga para o título, as linhas vazias acima da tabela e o cabeçalho.
    static let keptRows = TableSnapshot.maximumRows + 20

    /// O teto do título de um cartão de tabela no pacote (`BoardPortablePackage`).
    static let maximumTitleCharacters = 1_000

    /// - Parameters:
    ///   - overflowRows: linhas preenchidas que o leitor contou, mas não guardou.
    ///   - blankResults: colunas com contas de resultado vazio, que não vêm em `source`: ajudam a reconhecer o cabeçalho acima delas.
    static func build(_ source: [Row], overflowRows: Int = 0, blankResults: Set<Int> = []) throws(TableImportError) -> TableImport {
        var rows = trimmed(source[...])
        guard !rows.isEmpty else { throw .empty }

        var title: String?
        if rows.count > 1, rows[rows.startIndex].count == 1, case .text(let text) = rows[rows.startIndex][0].cell.value,
            // Um parágrafo não é título: o cartão não o guardaria inteiro, e o mural não poderia mais ser copiado.
            text.count <= maximumTitleCharacters
        {
            let rest = trimmed(rows.dropFirst())
            if let next = rest.first, next.count > 1 {
                title = text
                rows = rest
            }
        }

        let first = rows.lazy.compactMap(\.first?.column).min() ?? 0
        let last = rows.lazy.compactMap(\.last?.column).max() ?? 0
        let width = min(last - first + 1, TableSnapshot.maximumColumns)
        var names = Array(repeating: "", count: width)
        if hasHeader(rows, blankResults: blankResults) {
            for (column, cell) in rows[rows.startIndex] where column - first < width { names[column - first] = cell.text }
            rows = rows.dropFirst()
        }

        let kept = rows.prefix(TableSnapshot.maximumRows)
        let cut = rows.dropFirst(TableSnapshot.maximumRows).count { !$0.isEmpty }
        var byColumn = Array(repeating: [Int: Cell](), count: width)
        for (index, row) in kept.enumerated() {
            for (column, cell) in row where column - first < width { byColumn[column - first][index] = cell }
        }
        var grid = Array(repeating: Array(repeating: TableSnapshot.Value.empty, count: width), count: kept.count)
        var columns: [TableSnapshot.Column] = []
        for (index, cells) in byColumn.enumerated() {
            let column = column(named: names[index], from: Array(cells.values))
            for (row, cell) in cells { grid[row][index] = value(of: cell, in: column) }
            columns.append(column)
        }
        let fitted = TableSnapshot(columns: columns, rows: grid).fitted()
        return TableImport(
            table: fitted.table, title: title, omittedRows: fitted.omittedRows + cut + overflowRows,
            omittedColumns: last - first + 1 - width)
    }

    private static func trimmed(_ rows: ArraySlice<Row>) -> ArraySlice<Row> {
        guard let first = rows.firstIndex(where: { !$0.isEmpty }), let last = rows.lastIndex(where: { !$0.isEmpty }) else { return [] }
        return rows[first...last]
    }

    /// A primeira linha é cabeçalho quando só tem texto, ou quando os números e datas dela são rótulos ("Produto | 2024 | 2025"): a
    /// primeira célula é texto (ou o canto vazio) e cada coluna de baixo mostra outro tipo de valor. Na dúvida, é uma linha de dados.
    private static func hasHeader(_ rows: ArraySlice<Row>, blankResults: Set<Int>) -> Bool {
        // Texto maior que um nome de coluna aceita fica como dado.
        guard rows.count > 1, let header = rows.first,
            header.allSatisfy({ $0.cell.text.count <= TableSnapshot.maximumTextCharacters })
        else { return false }
        let labels = header.filter { if case .text = $0.cell.value { false } else { true } }
        if labels.isEmpty { return true }
        guard labels.first?.column != rows.lazy.compactMap(\.first?.column).min() else { return false }
        let below = rows.dropFirst().joined()
        let differing = Set(below.filter { !isLabelLike($0.cell, allowsDecimals: true) }.map(\.column))
            .union(blankResults.subtracting(below.map(\.column)))
        return labels.allSatisfy { isLabelLike($0.cell, allowsDecimals: false) && differing.contains($0.column) }
    }

    /// Um ano é um inteiro puro: em dinheiro, em porcentagem ou com milhar, é um valor. "2000,00" não dá nome a uma coluna, mas também
    /// não prova que o "2000" de cima seja um ano.
    private static func isLabelLike(_ cell: Cell, allowsDecimals: Bool) -> Bool {
        switch cell.value {
        case .date: true
        case .number(let number):
            number.rounded() == number && (1_900...2_100).contains(number) && cell.format?.usesGrouping != true
                && (cell.format?.style ?? .decimal) == .decimal && (allowsDecimals || (cell.format?.decimals ?? 0) == 0)
        case .text, .empty: false
        }
    }

    private static func column(named name: String, from cells: [Cell]) -> TableSnapshot.Column {
        // Um código com zeros à esquerda ("007") mostra que os outros números da coluna também são códigos.
        guard !cells.contains(where: { TableText.isCode($0.text) }) else { return .init(name: name) }
        var dates = 0
        var styles: [TableSnapshot.NumberFormat: Int] = [:]
        for cell in cells {
            switch cell.value {
            case .date: dates += 1
            case .number: styles[styleKey(cell.format), default: 0] += 1
            case .text, .empty: break
            }
        }
        if dates * 2 > cells.count { return .init(name: name, kind: .date) }
        guard styles.values.reduce(0, +) * 2 > cells.count,
            var format = styles.max(by: { ($0.value, $1.key.style.rawValue) < ($1.value, $0.key.style.rawValue) })?.key
        else { return .init(name: name) }
        let same = cells.filter { if case .number = $0.value { styleKey($0.format) == format } else { false } }
        let decimals = Set(same.map { $0.format?.decimals })
        format.decimals = decimals.count == 1 ? decimals.first.flatMap(\.self) : nil
        format.usesGrouping = same.contains { $0.format?.usesGrouping == true }
        return .init(name: name, kind: .number, format: format)
    }

    /// O que separa um jeito de número do outro: estilo e moeda. As casas e o milhar se acertam pela coluna.
    private static func styleKey(_ format: TableSnapshot.NumberFormat?) -> TableSnapshot.NumberFormat {
        .init(style: format?.style ?? .decimal, currencyCode: format?.currencyCode)
    }

    private static func value(of cell: Cell, in column: TableSnapshot.Column) -> TableSnapshot.Value {
        switch (cell.value, column.kind) {
        case (.date, .date): cell.value
        // "10%" numa coluna de reais apareceria como "R$ 0,10": fica o texto da origem.
        case (.number, .number) where styleKey(cell.format) == column.format.map(styleKey): cell.value
        default: .text(cell.text)
        }
    }
}

/// Texto separado por tabulação (o que o Excel e o Numbers copiam) e arquivos CSV.
///
/// O leitor do sistema (`TabularData`) não serve aqui: recusa linhas de tamanhos diferentes e acentos do Windows, não entende a
/// vírgula decimal e transforma o código "007" no número 7.
public enum TableText {
    public static let maximumFileBytes = 64 * 1024 * 1024

    /// A tabela de um texto copiado, ou `nil` quando ele não é uma: precisa de 2 linhas e 2 colunas preenchidas e do mesmo número de
    /// tabulações em todas as linhas. Um texto comum com uma tabulação solta não passa.
    public static func pasted(_ text: String, locale: Locale = .autoupdatingCurrent) -> TableImport? {
        guard text.contains("\t"), text.utf8.count <= maximumFileBytes else { return nil }
        guard let lines = split(Array(text.utf8), by: UInt8(ascii: "\t"), limit: TableBuilder.keptRows) else { return nil }
        var fields = lines.fields
        while let last = fields.last, last.count == 1, isBlank(last[0]) { fields.removeLast() }
        guard fields.count > 1, lines.width > 1, lines.isRegular, fields.allSatisfy({ $0.count == lines.width }) else { return nil }
        let rows = typed(fields, prefersComma: nil, locale: locale)
        guard rows.count(where: { !$0.isEmpty }) > 1, Set(rows.joined().map(\.column)).count > 1 else { return nil }
        return try? TableBuilder.build(rows, overflowRows: lines.overflow)
    }

    /// O texto a pôr numa nota no lugar de células copiadas; `nil` quando não é uma tabela ou ela não caberia inteira.
    public static func markdown(ofPasted text: String, locale: Locale = .autoupdatingCurrent) -> String? {
        guard let read = pasted(text, locale: locale), read.omissionNotice == nil else { return nil }
        return (read.title.map { "\($0)\n\n" } ?? "") + read.table.markdown(locale: locale)
    }

    /// Um arquivo CSV (ou texto tabulado): descobre o separador, a vírgula decimal e a codificação.
    public static func table(fromCSV data: Data, locale: Locale = .autoupdatingCurrent) throws(TableImportError) -> TableImport {
        guard data.count <= maximumFileBytes else { throw .tooLarge }
        var bytes = Array(decoded(data).utf8)
        var delimiter: UInt8?
        // "sep=;" na primeira linha é uma instrução para o Excel, não um dado.
        if bytes.count > 5, String(decoding: bytes.prefix(4), as: UTF8.self).lowercased() == "sep=",
            [lineFeed, carriageReturn].contains(bytes[5]),
            ![lineFeed, carriageReturn, quote].contains(bytes[4])
        {
            delimiter = bytes[4]
            bytes.removeFirst(5)
        }
        var separator = delimiter ?? self.delimiter(of: bytes)
        if delimiter == nil, separator == UInt8(ascii: ","), locale.decimalSeparator == ",", isSingleDecimalColumn(bytes) {
            separator = UInt8(ascii: ";")
        }
        // Com ";" separando as colunas, a vírgula está livre para os centavos: é o CSV que o Excel grava no Brasil e na Europa.
        guard let lines = split(bytes, by: separator, limit: TableBuilder.keptRows) else { throw .tooLarge }
        let rows = typed(lines.fields, prefersComma: separator == UInt8(ascii: ";") ? true : nil, locale: locale)
        return try TableBuilder.build(rows, overflowRows: lines.overflow)
    }

    // MARK: Texto em células

    private static let quote = UInt8(ascii: "\"")
    private static let lineFeed = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    /// Mais colunas que isto não são uma tabela que caiba num cartão, e guardar cada campo tomaria a memória do Mac.
    private static let maximumFields = 1_000

    struct Lines {
        var fields: [[String]] = []
        /// Linhas preenchidas depois do limite: contadas, não guardadas.
        var overflow = 0
        /// Se as linhas contadas têm tantos campos quanto a primeira.
        var isRegular = true
        var width: Int { fields.first?.count ?? 0 }
    }

    /// Linhas e campos, com aspas em volta do campo que tem separador, quebra de linha ou aspas (dobradas) dentro. `nil` quando alguma
    /// linha tem campos demais. Com `stopsAtLimit`, o resto do texto nem é lido.
    static func split(_ bytes: [UInt8], by delimiter: UInt8, limit: Int, stopsAtLimit: Bool = false) -> Lines? {
        // Aspas que nunca fecham são parte do texto; seguir a regra delas engoliria o resto da tabela numa célula.
        split(bytes, by: delimiter, limit: limit, stopsAtLimit: stopsAtLimit, quoting: true)
            ?? split(bytes, by: delimiter, limit: limit, stopsAtLimit: stopsAtLimit, quoting: false)
    }

    private static func split(
        _ bytes: [UInt8], by delimiter: UInt8, limit: Int, stopsAtLimit: Bool, quoting: Bool
    ) -> Lines? {
        var lines = Lines()
        var row: [String] = []
        var field: [UInt8] = []
        var isQuoted = false
        var index = 0
        func endRow() {
            if lines.fields.count < limit {
                lines.fields.append(row)
            } else if row.contains(where: { !isBlank($0) }) {
                lines.overflow += 1
                if row.count != lines.width { lines.isRegular = false }
            }
            row = []
        }
        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
        }
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if isQuoted {
                if byte != quote {
                    field.append(byte)
                } else if index < bytes.count, bytes[index] == quote {
                    field.append(quote)
                    index += 1
                } else {
                    isQuoted = false
                }
            } else if byte == quote, quoting, field.isEmpty {
                isQuoted = true
            } else if byte == delimiter {
                endField()
                if row.count >= maximumFields { return nil }
            } else if byte == lineFeed || byte == carriageReturn {
                if byte == carriageReturn, index < bytes.count, bytes[index] == lineFeed { index += 1 }
                endField()
                endRow()
                if stopsAtLimit, lines.fields.count == limit { return lines }
            } else {
                field.append(byte)
            }
        }
        guard !isQuoted else { return nil }
        if !field.isEmpty || !row.isEmpty {
            endField()
            endRow()
        }
        return lines
    }

    /// O separador que aparece o mesmo número de vezes em quase todas as linhas do começo. A tabulação e o ";" vêm antes da vírgula,
    /// que também é a dos centavos.
    private static func delimiter(of bytes: [UInt8]) -> UInt8 {
        let candidates = [UInt8(ascii: "\t"), UInt8(ascii: ";"), UInt8(ascii: ",")]
        let scores = candidates.map { candidate -> Double in
            guard let sample = split(bytes, by: candidate, limit: 50, stopsAtLimit: true) else {
                // Campos demais em quase todas as linhas também mostram o separador: com outro, cada linha viraria uma célula, sem aviso.
                // Numa linha só, é uma célula com código ou HTML cheio de ";".
                let lines = bytes.split(separator: lineFeed, maxSplits: 50).prefix(50)
                return Double(lines.count { $0.count { $0 == candidate } >= maximumFields }) / Double(max(1, lines.count))
            }
            let counts = sample.fields.map(\.count)
            let common = Dictionary(grouping: counts, by: \.self).max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }
            guard let common, common.key > 1 else { return 0 }
            return Double(common.value.count) / Double(counts.count)
        }
        if let clear = scores.firstIndex(where: { $0 >= 0.8 }) { return candidates[clear] }
        return scores.max().flatMap { best in best > 0 ? scores.firstIndex(of: best) : nil }.map { candidates[$0] } ?? candidates[2]
    }

    /// Uma coluna só, com nome e números de vírgula decimal ("Valor", "1,5", "2,5"): ali a vírgula não separa nada.
    private static func isSingleDecimalColumn(_ bytes: [UInt8]) -> Bool {
        guard let sample = split(bytes, by: UInt8(ascii: ";"), limit: 50, stopsAtLimit: true) else { return false }
        let lines = sample.fields.map { $0.joined(separator: ";").trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let name = lines.first, !name.contains(","), lines.count > 1 else { return false }
        return lines.dropFirst().allSatisfy { number($0, decimalComma: true) != nil }
    }

    /// UTF-8 ou UTF-16 (com a marca no começo); sem isso, UTF-8 e, se os bytes não forem, os acentos do Windows.
    private static func decoded(_ data: Data) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) {
            return text
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
    }

    // MARK: Tipos

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    static func typed(_ fields: [[String]], prefersComma: Bool? = nil, locale: Locale) -> [TableBuilder.Row] {
        let comma = usesDecimalComma(fields, fallback: prefersComma ?? (locale.decimalSeparator == ","))
        let dayFirst = isDayFirst(fields, locale: locale)
        return fields.map { row in
            row.enumerated().compactMap { column, field in
                let text = field.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                // O apóstrofo que a exportação pôs na frente de um texto com cara de fórmula (`TableSnapshot.inert`).
                if text.hasPrefix("'"), case let original = String(text.dropFirst()), TableSnapshot.inert(original) == text {
                    return (column, .init(value: .text(original), text: original))
                }
                if let number = number(text, decimalComma: comma, locale: locale) {
                    return (column, .init(value: .number(number.value), format: number.format, text: text))
                }
                if let date = date(text, dayFirst: dayFirst) { return (column, .init(value: .date(date), text: text)) }
                return (column, .init(value: .text(text), text: text))
            }
        }
    }

    /// Um valor como "1.234,56" ou "0,5" só faz sentido com vírgula decimal, e "1,234.56" só com ponto. "1.500" serve aos dois: quem
    /// decide é o resto da tabela e, sem nenhuma prova, a região do Mac.
    private static func usesDecimalComma(_ fields: [[String]], fallback: Bool) -> Bool {
        var comma = 0
        var point = 0
        for field in fields.prefix(TableBuilder.keptRows).joined()
        where field.utf8.count < 40 && field.contains(where: { $0 == "," || $0 == "." }) {
            let text = field.trimmingCharacters(in: .whitespacesAndNewlines)
            switch (number(text, decimalComma: true) != nil, number(text, decimalComma: false) != nil) {
            case (true, false): comma += 1
            case (false, true): point += 1
            default: break
            }
        }
        return comma == point ? fallback : comma > point
    }

    private static let currencies: [(symbol: String, code: String)] = [
        ("R$", "BRL"), ("US$", "USD"), ("$", "USD"), ("€", "EUR"), ("£", "GBP"), ("¥", "JPY"),
    ]

    /// Só o "$" muda de moeda conforme a região: no México são pesos.
    private static func code(of currency: (symbol: String, code: String), locale: Locale) -> String {
        guard currency.symbol == "$", locale.currencySymbol == "$", let local = locale.currency?.identifier else { return currency.code }
        return local
    }

    /// A moeda de um formato de célula do Excel, sem os sinais que mostram o número. O símbolo tem de ser igual: "AR$" não é real. De uma
    /// moeda desconhecida fica o número, sem símbolo, em vez de um símbolo errado.
    static func currencyCode(inFormat format: String, locale: Locale = .autoupdatingCurrent) -> String? {
        let symbol = format.filter { !"0#?.,+-()/% ".contains($0) && !$0.isWhitespace }
        if let known = currencies.first(where: { $0.symbol == symbol }) { return code(of: known, locale: locale) }
        return Locale.commonISOCurrencyCodes.contains(symbol) ? symbol : nil
    }

    /// "007": os zeros fazem parte do código (CEP, conta), e um número os perderia. O mesmo vale para mais de 15 algarismos, que não
    /// cabem num número de planilha sem arredondar.
    static func isCode(_ text: String) -> Bool {
        text.utf8.count > 1 && text.utf8.allSatisfy { (0x30...0x39).contains($0) } && (text.hasPrefix("0") || text.utf8.count > 15)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }

    /// O número que o texto mostra, com o jeito de mostrá-lo; `nil` para qualquer coisa que não seja inteira um número.
    static func number(
        _ source: String, decimalComma: Bool, locale: Locale = .autoupdatingCurrent
    ) -> (value: Double, format: TableSnapshot.NumberFormat)? {
        guard source.utf8.count < 64, !isCode(source) else { return nil }
        var text = source[...]
        var format = TableSnapshot.NumberFormat(decimals: 0)
        var sign = ""
        // Sinal, parênteses de negativo, moeda e "%" vêm em qualquer ordem: "-R$ 5", "R$ -5", "R$ (5)".
        while let first = text.first, let last = text.last, !(isDigit(first.unicodeScalars.first!) && isDigit(last.unicodeScalars.last!)) {
            if first.isWhitespace {
                text.removeFirst()
            } else if last.isWhitespace {
                text.removeLast()
            } else if sign.isEmpty, "+-\u{2212}".contains(first) {
                sign = first == "+" ? "+" : "-"
                text.removeFirst()
            } else if sign.isEmpty, first == "(", last == ")" {
                sign = "-"
                text = text.dropFirst().dropLast()
            } else if format.style == .decimal, last == "%" {
                format.style = .percent
                text.removeLast()
            } else if format.style == .decimal, let currency = currencies.first(where: { text.hasPrefix($0.symbol) }) {
                format.style = .currency
                format.currencyCode = code(of: currency, locale: locale)
                text.removeFirst(currency.symbol.count)
            } else if format.style == .decimal, let currency = currencies.first(where: { text.hasSuffix($0.symbol) }) {
                format.style = .currency
                format.currencyCode = code(of: currency, locale: locale)
                text.removeLast(currency.symbol.count)
            } else {
                return nil
            }
        }

        // Milhares só valem de três em três: "1.234" e "1 234" são números, "12.34" (com vírgula decimal) e "12 34" não.
        var rest = text.unicodeScalars
        var whole = ""
        var run = 0
        var groups = 0
        while let scalar = rest.first {
            if isDigit(scalar) {
                whole.unicodeScalars.append(scalar)
                run += 1
            } else if scalar == (decimalComma ? "." : ",") || scalar == "'" || scalar.properties.isWhitespace {
                guard groups == 0 ? (1...3).contains(run) : run == 3 else { return nil }
                groups += 1
                run = 0
            } else {
                break
            }
            rest.removeFirst()
        }
        guard !whole.isEmpty, groups == 0 || run == 3, !(whole.count > 1 && whole.hasPrefix("0")) else { return nil }
        var fraction = ""
        if rest.first == (decimalComma ? "," : ".") {
            fraction = String(rest.dropFirst().prefix(while: isDigit))
            guard !fraction.isEmpty else { return nil }
            rest = rest.dropFirst(fraction.count + 1)
        }
        var exponent = 0
        if let mark = rest.first {
            // Com potência não há separador de milhar: "1.234e-5" só pode ter ponto decimal.
            let rawExponent = String(rest.dropFirst()).replacing("\u{2212}", with: "-")
            guard mark == "E" || mark == "e", groups == 0, let written = Int(rawExponent), (-400...400).contains(written)
            else { return nil }
            exponent = written
        }
        // Mais algarismos significativos que um número de planilha guarda: seriam arredondados (zeros à esquerda de decimais não contam).
        let significantDigits =
            whole == "0"
            ? fraction.drop(while: { $0 == "0" }).count
            : whole.count + fraction.count
        guard significantDigits <= 17 else { return nil }
        let power = format.style == .percent ? exponent - 2 : exponent
        guard let value = Double("\(sign)\(whole).\(fraction.isEmpty ? "0" : fraction)e\(power)"), value.isFinite else { return nil }
        format.decimals = exponent == 0 ? fraction.count : nil
        format.usesGrouping = groups > 0
        return (value, format)
    }

    /// Os três números de uma data ("31/01/2026", "2026-01-31") e a hora, se houver. Ano de dois algarismos só com barras: "1.2.10" é
    /// mais provavelmente uma versão.
    private static func dateParts(_ text: String) -> (day: [Substring], time: [Int])? {
        guard (6...19).contains(text.utf8.count), text.utf8.first.map({ (0x30...0x39).contains($0) }) == true,
            let separator = text.first(where: { !$0.isNumber }), "/.-".contains(separator)
        else { return nil }
        let halves = text.split(maxSplits: 1) { $0 == " " || $0 == "T" }
        let day = halves[0].split(separator: separator, omittingEmptySubsequences: false)
        guard day.count == 3, day.allSatisfy({ (1...4).contains($0.count) && $0.unicodeScalars.allSatisfy(isDigit) }), day[1].count < 3
        else { return nil }
        guard day[0].count == 4 && day[2].count < 3 || day[0].count < 3 && (day[2].count == 4 || day[2].count == 2 && separator == "/")
        else { return nil }
        guard halves.count > 1 else { return (day, []) }
        let time = halves[1].split(separator: ":", omittingEmptySubsequences: false).compactMap { $0.count < 3 ? Int($0) : nil }
        return (2...3).contains(time.count) && time.count == halves[1].count(where: { $0 == ":" }) + 1 ? (day, time) : nil
    }

    /// "31/01" prova que o dia vem primeiro e "01/31", que vem o mês; "01/02" segue o que os outros provaram ou, sem prova, o Mac.
    private static func isDayFirst(_ fields: [[String]], locale: Locale) -> Bool {
        var balance = 0
        for field in fields.prefix(TableBuilder.keptRows).joined() {
            guard let day = dateParts(field.trimmingCharacters(in: .whitespacesAndNewlines))?.day, day[0].count < 3,
                let first = Int(day[0]), let second = Int(day[1])
            else { continue }
            if first > 12, second <= 12 { balance += 1 }
            if second > 12, first <= 12 { balance -= 1 }
        }
        guard balance == 0 else { return balance > 0 }
        let order = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? ""
        return order.firstIndex(of: "d") ?? order.startIndex < order.firstIndex(of: "M") ?? order.endIndex
    }

    static func date(_ text: String, dayFirst: Bool) -> Date? {
        guard let (day, time) = dateParts(text), let a = Int(day[0]), let b = Int(day[1]), let c = Int(day[2]) else { return nil }
        var parts = DateComponents(hour: time.first ?? 0, minute: time.dropFirst().first ?? 0, second: time.dropFirst(2).first ?? 0)
        if day[0].count == 4 {
            (parts.year, parts.month, parts.day) = (a, b, c)
        } else {
            parts.year = day[2].count == 4 ? c : c < 30 ? 2000 + c : 1900 + c
            (parts.day, parts.month) = dayFirst ? (a, b) : (b, a)
        }
        guard parts.isValidDate(in: TableSnapshot.calendar) else { return nil }
        return TableSnapshot.calendar.date(from: parts)
    }
}
