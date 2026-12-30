import Foundation

/// A tabela para ver e copiar: a ordem na tela e o texto copiado nunca mudam os dados guardados.
extension TableSnapshot {
    /// Uma linha com o lugar dela na tabela: ordenar a tela não troca a identidade das linhas marcadas.
    public struct Line: Identifiable, Hashable, Sendable {
        public let id: Int
        public let cells: [Value]
    }

    public var lines: [Line] { rows.enumerated().map { Line(id: $0.offset, cells: $0.element) } }

    /// A ordem por uma coluna: números, datas e textos em grupos, porque uma coluna de números pode ter um "#DIV/0!" no meio. As
    /// vazias ficam no fim nas duas direções, como no Excel e no Numbers.
    public struct LineOrder: SortComparator, Hashable, Sendable {
        public let column: Int
        public var order: SortOrder

        public init(column: Int, order: SortOrder = .forward) {
            self.column = column
            self.order = order
        }

        public func compare(_ lhs: Line, _ rhs: Line) -> ComparisonResult {
            let (left, right) = (lhs.cells[column], rhs.cells[column])
            switch (left == .empty, right == .empty) {
            case (true, true): return .orderedSame
            case (true, false): return .orderedDescending
            case (false, true): return .orderedAscending
            case (false, false): break
            }
            let result = Self.ascending(left, right)
            guard order == .reverse else { return result }
            return switch result {
            case .orderedAscending: .orderedDescending
            case .orderedDescending: .orderedAscending
            case .orderedSame: .orderedSame
            }
        }

        private static func ascending(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
            switch (lhs, rhs) {
            case (.number(let left), .number(let right)):
                left < right ? .orderedAscending : left > right ? .orderedDescending : .orderedSame
            case (.date(let left), .date(let right)): left.compare(right)
            case (.text(let left), .text(let right)): left.localizedStandardCompare(right)
            default: rank(lhs) < rank(rhs) ? .orderedAscending : .orderedDescending
            }
        }

        private static func rank(_ value: Value) -> Int {
            switch value {
            case .number: 0
            case .date: 1
            case .text: 2
            case .empty: 3
            }
        }
    }

    public var hasColumnNames: Bool { columns.contains { !$0.name.isEmpty } }

    /// O texto que o Excel e o Numbers colam em células: colunas por tabulação, linhas por quebra, com os valores como aparecem na
    /// tela. `rows` são os lugares das linhas, na ordem pedida; sem eles, a tabela inteira com os nomes das colunas.
    public func tabSeparated(rows picked: [Int]? = nil, locale: Locale = .autoupdatingCurrent) -> String {
        var output: [[String]] = picked == nil && hasColumnNames ? [columns.map { Self.inert($0.name) }] : []
        for row in picked ?? Array(rows.indices) {
            output.append(
                columns.indices.map {
                    if case .text(let text) = rows[row][$0] { Self.inert(text) } else { text(row: row, column: $0, locale: locale) }
                })
        }
        return output.map { $0.map { Self.quoted($0, separator: "\t") }.joined(separator: "\t") }.joined(separator: "\n")
    }

    /// A tabela inteira em CSV, sem arredondar: os números com todas as casas, as porcentagens com "%" e as datas como 2026-01-31, que
    /// qualquer programa lê igual. Com vírgula decimal o separador é ";", como o Excel espera no Brasil.
    public func csv(locale: Locale = .autoupdatingCurrent) -> String {
        let separator: Character = locale.decimalSeparator == "," ? ";" : ","
        var output: [[String]] = hasColumnNames ? [columns.map { Self.inert($0.name) }] : []
        for row in rows {
            output.append(zip(row, columns).map { $0.exact(percent: $1.format?.style == .percent, locale: locale) })
        }
        // Com uma coluna só, o separador não aparece no arquivo, e quem o lê tomaria a vírgula de "1,5" por ele: aspas a protegem.
        let isSingle = columns.count == 1
        return output.map { cells in
            cells.map { Self.quoted($0, separator: isSingle && $0.contains(",") ? "," : separator) }.joined(separator: String(separator))
                + "\r\n"
        }.joined()
    }

    /// Até onde os espaços alinham uma coluna em Markdown. Sem teto, uma célula de 10 mil letras encheria de espaços todas as linhas, e o
    /// rascunho passaria do tamanho que o Editor grava.
    private static let maximumAlignedWidth = 80

    /// A barra do texto vira "\|". As invertidas logo antes dela dobram: sem isso, "a\|b" sairia como o fim de uma célula.
    private static func markdownCell(_ text: String) -> String {
        var cell = ""
        var slashes = 0
        for character in text {
            if character == "|" { cell += String(repeating: "\\", count: slashes + 1) }
            slashes = character == "\\" ? slashes + 1 : 0
            cell.append(character)
        }
        return cell
    }

    /// A tabela em Markdown, com as colunas alinhadas por espaços: a nota a mostra em letra de largura fixa, como está escrita.
    public func markdown(locale: Locale = .autoupdatingCurrent) -> String {
        let lines = ([columns.map(\.name)] + rows.indices.map { row in columns.indices.map { text(row: row, column: $0, locale: locale) } })
            .map { $0.map { Self.markdownCell($0).split(whereSeparator: \.isNewline).joined(separator: " ") } }
        let widths = columns.indices.map { column in min(max(3, lines.map { $0[column].count }.max() ?? 0), Self.maximumAlignedWidth) }
        func line(_ cells: [String]) -> String { "| \(cells.joined(separator: " | ")) |" }
        var output = lines.map { cells in
            line(
                columns.indices.map { column in
                    let space = String(repeating: " ", count: max(0, widths[column] - cells[column].count))
                    return columns[column].kind == .number ? space + cells[column] : cells[column] + space
                })
        }
        output.insert(
            line(
                columns.indices.map {
                    String(repeating: "-", count: widths[$0] - (columns[$0].kind == .number ? 1 : 0))
                        + (columns[$0].kind == .number ? ":" : "")
                }),
            at: 1)
        return output.joined(separator: "\n")
    }

    /// Um texto que a planilha executaria como fórmula sai com um apóstrofo na frente; `TableText` o tira ao ler de volta. O mural pode ter
    /// vindo de outra pessoa. "-5 °C" e "+55 (11)…" não são fórmula e ficam como estão. Um texto que já era "'=A1" ganha outro apóstrofo,
    /// para voltar igual.
    static func inert(_ text: String) -> String {
        let content = text.drop { $0 == "'" }
        guard content.count > 1, let first = content.first, "=+-@".contains(first) else { return text }
        // Sem "=", só o que chama uma função ("SUM(") ou fala com outra folha ou programa ("Folha!A1", "cmd|").
        let isFormula =
            first == "=" || content.contains(/\p{L}[\p{L}\p{N}._]*\(/)
            || content.contains { "|!".contains($0) } && content.contains(where: \.isLetter)
        return isFormula ? "'" + text : text
    }

    /// Aspas só quando o texto as pede: separador, quebra de linha ou aspas dentro.
    static func quoted(_ text: String, separator: Character) -> String {
        guard text.contains(where: { $0 == separator || $0 == "\"" || $0.isNewline }) else { return text }
        return "\"\(text.replacing("\"", with: "\"\""))\""
    }
}

extension TableSnapshot.Value {
    /// O valor inteiro, sem o arredondamento da tela. Números fora da faixa decimal comum saem em notação científica
    /// (preservando o separador decimal regional) para sobreviverem à reimportação CSV sem virar texto.
    fileprivate func exact(percent: Bool, locale: Locale) -> String {
        switch self {
        case .empty: ""
        case .text(let text): TableSnapshot.inert(text)
        case .number(let number) where percent:
            if number != 0 && !(1e-6..<1e13).contains(abs(number)) {
                number.formatted(.percent.notation(.scientific).grouping(.never).precision(.significantDigits(1...15)).locale(locale))
            } else {
                number.formatted(.percent.grouping(.never).precision(.significantDigits(1...15)).locale(locale))
            }
        case .number(let number):
            if number != 0 && !(1e-6..<1e15).contains(abs(number)) {
                number.formatted(.number.notation(.scientific).grouping(.never).precision(.significantDigits(1...17)).locale(locale))
            } else {
                number.formatted(.number.grouping(.never).precision(.significantDigits(1...17)).locale(locale))
            }
        case .date(let date):
            date.formatted(
                TableSnapshot.hasTime(date)
                    ? .iso8601.year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false)
                    : .iso8601.year().month().day())
        }
    }
}
