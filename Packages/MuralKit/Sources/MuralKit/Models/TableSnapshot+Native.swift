import Foundation

/// A tabela pequena criada no mural, a única que se edita célula a célula. A que veio do Excel, do Numbers ou de um arquivo continua só
/// para ver: a edição dela é na origem.
extension TableSnapshot {
    public static let maximumNativeRows = 50
    public static let maximumNativeColumns = 10

    /// Uma tabela vazia para começar a preencher.
    public static func blank(rows: Int = 3, columns: Int = 3) -> TableSnapshot {
        TableSnapshot(
            columns: Array(repeating: Column(), count: columns),
            rows: Array(repeating: Array(repeating: .empty, count: columns), count: rows),
            isNative: true)
    }

    public var canInsertRow: Bool { isNative && rows.count < Self.maximumNativeRows }
    public var canInsertColumn: Bool { isNative && columns.count < Self.maximumNativeColumns }

    /// Troca uma célula pelo que a pessoa digitou. Só ela é relida: as outras guardam o valor inteiro, e não o que a tela mostra dele.
    /// Um texto maior que `maximumTextCharacters` não entra: cortar o fim perderia em silêncio o que a pessoa escreveu.
    public mutating func setText(_ text: String, row: Int, column: Int, locale: Locale = .autoupdatingCurrent) {
        guard text.count <= Self.maximumTextCharacters, rows.indices.contains(row), columns.indices.contains(column) else { return }
        set(TableText.typed([[text]], locale: locale)[0].first?.cell ?? .init(value: .empty, text: ""), row: row, column: column)
    }

    fileprivate mutating func set(_ cell: TableBuilder.Cell, row: Int, column: Int) {
        rows[row][column] = .empty
        var value = cell.value
        if case .number(let number) = value, var typed = cell.format {
            // Como no Excel, o número sem símbolo é da coluna: "30" numa de reais são R$ 30, e numa de porcentagem são 30%.
            if typed.style == .decimal, let format = columns[column].format, format.style != .decimal {
                if format.style == .percent { value = .number(number / 100) }
                typed.style = format.style
                typed.currencyCode = format.currencyCode
                typed.usesGrouping = typed.usesGrouping || format.usesGrouping
            }
            if !adopt(typed, in: column) { value = .text(cell.text) }
        }
        rows[row][column] = value
        settle(column)
    }

    /// Como em `setText`, um nome grande demais não entra, em vez de entrar cortado.
    public mutating func rename(column: Int, to name: String) {
        guard name.count <= Self.maximumTextCharacters, columns.indices.contains(column) else { return }
        columns[column].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public mutating func insertRow(at row: Int) {
        guard canInsertRow, (0...rows.count).contains(row) else { return }
        rows.insert(Array(repeating: .empty, count: columns.count), at: row)
    }

    public mutating func removeRow(at row: Int) {
        guard rows.count > 1, rows.indices.contains(row) else { return }
        rows.remove(at: row)
    }

    public mutating func insertColumn(at column: Int) {
        guard canInsertColumn, (0...columns.count).contains(column) else { return }
        columns.insert(Column(), at: column)
        for row in rows.indices { rows[row].insert(.empty, at: column) }
        chart = chart?.remapped { $0 < column ? $0 : $0 + 1 }
    }

    /// O gráfico acompanha: sem a coluna que ele desenhava, some, e o cartão volta a mostrar a tabela.
    public mutating func removeColumn(at column: Int) {
        guard columns.count > 1, columns.indices.contains(column) else { return }
        columns.remove(at: column)
        for row in rows.indices { rows[row].remove(at: column) }
        chart = chart?.remapped { $0 == column ? nil : $0 < column ? $0 : $0 - 1 }
        if chart == nil { showsChart = false }
    }

    /// O jeito de mostrar os números da coluna passa a caber também este. `false` se ele é de outro tipo ("10%" numa coluna de reais) e a
    /// coluna já tem números: aí fica o texto digitado, senão "10%" apareceria como "R$ 0,10".
    private mutating func adopt(_ typed: NumberFormat, in column: Int) -> Bool {
        guard rows.contains(where: { $0[column].number != nil }) else {
            columns[column].format = typed
            return true
        }
        var format = columns[column].format ?? NumberFormat()
        guard format.style == typed.style, format.currencyCode == typed.currencyCode else { return false }
        // As casas só aumentam: nenhum algarismo digitado some da tela.
        format.decimals = if let shown = format.decimals, let new = typed.decimals { max(shown, new) } else { nil }
        // Se já há milhares sem separador, podem ser anos: 2026 não pode virar "2.026" por causa de outra célula.
        if typed.usesGrouping, !rows.contains(where: { abs($0[column].number ?? 0) >= 1_000 }) { format.usesGrouping = true }
        columns[column].format = format
        return true
    }

    /// O tipo da coluna pelo que há nela agora: o da maioria das células preenchidas.
    private mutating func settle(_ column: Int) {
        var numbers = 0
        var dates = 0
        var filled = 0
        for row in rows {
            switch row[column] {
            case .empty: continue
            case .number: numbers += 1
            case .date: dates += 1
            case .text: break
            }
            filled += 1
        }
        columns[column].kind = numbers * 2 > filled ? .number : dates * 2 > filled ? .date : .text
        if numbers == 0 { columns[column].format = nil }
    }
}

extension TableSnapshot.Chart {
    /// O mesmo gráfico depois de colunas mudarem de lugar; `nil` quando não sobra nenhuma coluna para desenhar.
    func remapped(_ place: (Int) -> Int?) -> Self? {
        var chart = self
        chart.values = values.compactMap(place)
        guard !chart.values.isEmpty else { return nil }
        chart.category = category.flatMap(place)
        let errors = (errors ?? [:]).reduce(into: [Int: Int]()) { result, pair in
            if let value = place(pair.key), let error = place(pair.value) { result[value] = error }
        }
        chart.errors = errors.isEmpty ? nil : errors
        return chart
    }
}

extension TableText {
    /// A tabela de um texto em Markdown que é só ela, como a que "Copiar como Markdown" põe na área de transferência. `nil` para
    /// qualquer outro texto e para a que passa do tamanho de uma tabela do mural: ela continua uma nota.
    public static func markdownTable(_ text: String, locale: Locale = .autoupdatingCurrent) -> TableSnapshot? {
        guard text.utf8.count <= TableSnapshot.maximumEncodedBytes else { return nil }
        // Uma linha vazia no meio termina a tabela: duas tabelas seguidas continuam uma nota, em vez de virarem uma só.
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard (3...TableSnapshot.maximumNativeRows + 2).contains(lines.count), lines.allSatisfy({ $0.hasPrefix("|") }) else { return nil }
        let fields = lines.map(markdownCells)
        let width = fields[0].count
        guard (1...TableSnapshot.maximumNativeColumns).contains(width), fields.allSatisfy({ $0.count == width }),
            fields[1].allSatisfy({ $0.wholeMatch(of: /:?-+:?/) != nil }),
            fields.joined().allSatisfy({ $0.count <= TableSnapshot.maximumTextCharacters })
        else { return nil }
        var table = TableSnapshot.blank(rows: fields.count - 2, columns: width)
        for (column, name) in fields[0].enumerated() { table.rename(column: column, to: name) }
        // Lida inteira, e não célula a célula: a vírgula decimal e a ordem do dia e do mês saem do conjunto.
        for (row, cells) in typed(Array(fields.dropFirst(2)), locale: locale).enumerated() {
            for (column, cell) in cells { table.set(cell, row: row, column: column) }
        }
        // Caracteres escapados no JSON (`"`, `\`) podem dobrar o tamanho serializado além do teto do pacote.
        return table.isValid ? table : nil
    }

    /// As células de uma linha "| a | b |"; "\|" é uma barra dentro da célula, e as barras invertidas antes dela vêm dobradas.
    private static func markdownCells(_ line: String) -> [String] {
        var cells = [""]
        var isEscaped = false
        for character in line.dropFirst() {
            switch character {
            case "|" where !isEscaped: cells.append("")
            case "|":
                let text = cells[cells.count - 1].dropLast()
                cells[cells.count - 1] = text.dropLast(text.reversed().prefix { $0 == "\\" }.count / 2) + "|"
            default: cells[cells.count - 1].append(character)
            }
            isEscaped = character == "\\" && !isEscaped
        }
        // A barra do fim fecha a última célula, e não abre outra.
        if cells.count > 1, cells.last?.allSatisfy(\.isWhitespace) == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
