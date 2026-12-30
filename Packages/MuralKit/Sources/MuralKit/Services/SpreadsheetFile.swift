import Foundation
import MuralBook

/// Uma pasta de trabalho do Excel (`.xlsx`, `.xlsm`), também a que o Numbers exporta. Só lê valores: fórmulas trazem o último resultado
/// gravado, e macros, imagens e formatação ficam de fora.
///
/// O arquivo vem de fora (fronteira de confiança): o `ZipArchive` barra bombas e nomes perigosos, o XML com entidades é recusado e a
/// memória depende só das células preenchidas, não do endereço que elas dizem ter.
public struct SpreadsheetFile: Sendable {
    public struct Sheet: Hashable, Sendable {
        public let name: String
        public let isHidden: Bool
        fileprivate let path: String
    }

    public let sheets: [Sheet]
    /// A planilha que estava aberta quando o arquivo foi salvo (se não está oculta), ou a primeira visível.
    public let suggestedSheet: Sheet

    private let archive: ZipArchive
    private let sharedStrings: [String]
    private let formats: [CellFormat]
    /// A base das datas do Excel antigo para Mac, quatro anos depois da comum.
    private let uses1904Dates: Bool

    public init(url: URL) throws(TableImportError) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw .unreadable }
        try self.init(data: data)
    }

    public init(data: Data) throws(TableImportError) {
        guard !data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) else { throw .protectedOrLegacy }
        let archive: ZipArchive
        do { archive = try ZipArchive(data: data) } catch {
            switch error as? ZipError {
            case .tooManyEntries, .entryTooLarge, .totalTooLarge, .suspiciousCompressionRatio, .zip64Unsupported: throw .tooLarge
            case .encrypted: throw .protectedOrLegacy
            default: throw .unreadable
            }
        }
        if archive.entry(named: "xl/workbook.xml") == nil, archive.entries.contains(where: { $0.name.hasPrefix("Index/") }) {
            throw .numbersDocument
        }
        self.archive = archive
        let rootLinks = try Self.links(at: "_rels/.rels", folder: "", in: archive)
        let workbook = rootLinks.values.first { $0.type.hasSuffix("/officeDocument") }?.path ?? "xl/workbook.xml"
        let folder = workbook.split(separator: "/").dropLast().joined(separator: "/")
        let file = workbook.split(separator: "/").last.map(String.init) ?? "workbook.xml"
        let links = try Self.links(at: "\(folder)/_rels/\(file).rels", folder: folder, in: archive)

        var sheets: [Sheet?] = []
        var active = 0
        var uses1904Dates = false
        try Self.read(workbook, in: archive) { name, attributes in
            switch name {
            // O Excel repete este elemento numa extensão, sem a data: a repetição não desfaz a primeira.
            case "workbookPr": if let base = attributes["date1904"] { uses1904Dates = ["1", "true"].contains(base) }
            case "workbookView": active = attributes["activeTab"].flatMap { Int($0) } ?? 0
            case "sheet":
                // Folha de gráfico não tem células; ela ainda conta na posição que `activeTab` usa.
                let id = attributes.first { $0.key == "id" || $0.key.hasSuffix(":id") }?.value
                let link = id.flatMap { links[$0] }.flatMap { $0.type.hasSuffix("/worksheet") ? $0 : nil }
                sheets.append(
                    link.map {
                        Sheet(name: attributes["name"] ?? "", isHidden: attributes["state"] ?? "visible" != "visible", path: $0.path)
                    })
            default: break
            }
        }
        // O Numbers põe na frente uma folha dele, que só diz que o documento foi exportado e aponta para as outras: não é dado da pessoa.
        // Sem outra folha à vista, ela é tudo o que há para mostrar.
        if sheets.dropFirst().contains(where: { $0?.isHidden == false }), let first = sheets[0],
            Self.isExportSummary(first.path, in: archive)
        {
            sheets[0] = nil
        }
        let readable = sheets.compactMap(\.self)
        let opened = sheets.indices.contains(active) ? sheets[active] : nil
        guard let suggested = opened.flatMap({ $0.isHidden ? nil : $0 }) ?? readable.first(where: { !$0.isHidden }) else {
            throw readable.isEmpty ? .empty : .allHidden
        }
        self.sheets = readable
        suggestedSheet = suggested
        self.uses1904Dates = uses1904Dates
        let texts = links.values.first { $0.type.hasSuffix("/sharedStrings") }
        sharedStrings = if let texts { try Self.strings(at: texts.path, in: archive) } else { [] }
        let styles = links.values.first { $0.type.hasSuffix("/styles") }
        formats = if let styles { try Self.formats(at: styles.path, in: archive) } else { [] }
    }

    public func table(from sheet: Sheet, locale: Locale = .autoupdatingCurrent) throws(TableImportError) -> TableImport {
        var rows: [TableBuilder.Row] = []
        var overflow = 0
        var firstRow: Int?
        var row = 0
        var column = 0
        var current: TableBuilder.Row = []
        var kind = ""
        var style = 0
        var value = ""
        var formula: String?
        var hasResult = false
        var blankResults: Set<Int> = []
        var element = ""
        var isPhonetic = false
        var hiddenColumns = IndexSet()
        var isHiddenRow = false
        var hiddenRows = IndexSet()
        var omittedHidden = false

        func endRow() {
            defer { current = [] }
            guard !isHiddenRow else {
                // Contabiliza índices distintos para que linhas ocultas duplicadas num XML malformado não desloquem linhas visíveis.
                if (1...1_048_576).contains(row) { hiddenRows.insert(row) }
                if !current.isEmpty { omittedHidden = true }
                return
            }
            guard !current.isEmpty else { return }
            // As ocultas anteriores não deixam buraco: a posição conta só as linhas à vista.
            let hiddenBefore = row > 1 ? hiddenRows.count(in: 1..<row) : 0
            let position = row - hiddenBefore
            let first = firstRow ?? position
            firstRow = first
            // As linhas vazias do meio ficam, porque separam blocos; as que passam da folga só contam se têm dados.
            guard position - first < TableBuilder.keptRows, position - first >= rows.count else {
                overflow += 1
                return
            }
            rows.append(contentsOf: Array(repeating: [], count: position - first - rows.count))
            rows.append(current.sorted { $0.column < $1.column })
        }
        try Self.read(sheet.path, in: archive) { name, attributes in
            element = name
            switch name {
            case "col":
                guard Self.isTrue(attributes["hidden"]), let first = attributes["min"].flatMap({ Int($0) }),
                    let last = attributes["max"].flatMap({ Int($0) }), first <= last, first >= 1, first <= 16_384
                else { break }
                hiddenColumns.insert(integersIn: first...min(last, 16_384))
            case "row":
                isHiddenRow = Self.isTrue(attributes["hidden"])
                // Fora da planilha o número não vale: num arquivo adulterado ele estouraria as contas abaixo.
                row = attributes["r"].flatMap { Int($0) }.flatMap { (1...1_048_576).contains($0) ? $0 : nil } ?? row + 1
                column = 0
            case "c":
                column = attributes["r"].flatMap(Self.column) ?? column + 1
                kind = attributes["t"] ?? "n"
                style = attributes["s"].flatMap { Int($0) } ?? 0
                value = ""
                formula = nil
                hasResult = false
            case "f": formula = ""
            case "v": hasResult = true
            case "rPh": isPhonetic = true
            default: break
            }
        } text: { text in
            switch element {
            case "v", "t": if !isPhonetic { value += text }
            case "f": formula = (formula ?? "") + text
            default: break
            }
        } end: { name in
            element = ""
            switch name {
            case "rPh": isPhonetic = false
            case "c":
                // Uma fórmula sem resultado gravado (o Numbers faz isso com as que dão erro) aparece como fórmula, não como vazio. Já o
                // texto vazio de `SE(A2="";"";…)` é um resultado (tipo texto, com `<v>`): a célula fica vazia, como na planilha.
                if value.isEmpty, kind != "str" || !hasResult, let formula {
                    (value, kind) = ("=" + (formula.isEmpty ? "…" : formula), "str")
                }
                guard (1...16_384).contains(column) else { break }
                // As colunas ocultas à esquerda não deixam lugar vazio.
                let position = column - hiddenColumns.count(in: 1...column)
                if let cell = cell(value, kind: kind, style: style, locale: locale) {
                    if hiddenColumns.contains(column) { omittedHidden = true } else { current.append((position, cell)) }
                } else if formula != nil, !hiddenColumns.contains(column) {
                    blankResults.insert(position)
                }
            case "row": endRow()
            default: break
            }
        }
        do throws(TableImportError) {
            var table = try TableBuilder.build(rows, overflowRows: overflow, blankResults: blankResults)
            table.omittedHidden = omittedHidden
            return table
        } catch .empty where omittedHidden {
            throw .allHidden
        }
    }

    private static func isTrue(_ attribute: String?) -> Bool { attribute == "1" || attribute == "true" }

    private func cell(_ raw: String, kind: String, style: Int, locale: Locale) -> TableBuilder.Cell? {
        func text(_ text: String) -> TableBuilder.Cell? {
            let clean = Self.clean(text)
            return clean.isEmpty ? nil : .init(value: .text(clean), text: clean)
        }
        switch kind {
        case "s":
            guard let index = Int(raw), sharedStrings.indices.contains(index), !sharedStrings[index].isEmpty else { return nil }
            return .init(value: .text(sharedStrings[index]), text: sharedStrings[index])
        case "str", "inlineStr", "e": return text(raw)
        case "b":
            switch raw {
            case "1", "true":
                return text(String(localized: "Verdadeiro", bundle: #bundle, comment: "Valor lógico numa célula de planilha"))
            case "0", "false": return text(String(localized: "Falso", bundle: #bundle, comment: "Valor lógico numa célula de planilha"))
            // Vazio ou desconhecido fica como veio, em vez de virar "Falso".
            default: return text(raw)
            }
        case "d":
            guard let date = TableText.date(String(raw.prefix(19)), dayFirst: true) else { return text(raw) }
            return .init(value: .date(date), text: TableSnapshot.text(.date(date), locale: locale))
        default:
            guard let number = Double(raw), number.isFinite else { return text(raw) }
            switch formats.indices.contains(style) ? formats[style] : .number(.init()) {
            case .number(let format):
                return .init(
                    value: .number(number), format: format, text: TableSnapshot.text(.number(number), format: format, locale: locale))
            case .date:
                guard let date = date(number) else { return .init(value: .number(number), text: raw) }
                return .init(value: .date(date), text: TableSnapshot.text(.date(date), locale: locale))
            case .time(let isElapsed): return text(Self.time(number, isElapsed: isElapsed))
            case .code(let digits):
                guard number >= 0, number < 1e15, number.rounded() == number else { return .init(value: .number(number), text: raw) }
                let shown = String(Int(number))
                // Sem zero a pôr na frente, segue número: uma coluna "00" só de 10 a 99 ainda serve para o gráfico.
                guard shown.count < digits else { return .init(value: .number(number), text: shown) }
                return text(String(repeating: "0", count: digits - shown.count) + shown)
            }
        }
    }

    private static func clean(_ text: String) -> String {
        text.replacing("_x000D_", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Dias contados de 30/12/1899 (o Excel acredita num 29/02/1900 que não existiu, então antes de março de 1900 é um dia a mais).
    private func date(_ serial: Double) -> Date? {
        let days = uses1904Dates ? serial + 1_462 : serial < 60 ? serial + 1 : serial
        guard (1..<2_958_466).contains(days) else { return nil }
        return Date(timeIntervalSinceReferenceDate: ((days - 36_892) * 86_400).rounded())
    }

    private static func time(_ days: Double, isElapsed: Bool) -> String {
        guard abs(days) < 1_000_000 else { return "\(days)" }
        let seconds = Int((abs(days) * 86_400).rounded())
        let hours = isElapsed ? seconds / 3_600 : seconds / 3_600 % 24
        let clock = [hours, seconds / 60 % 60, seconds % 60].map { $0.formatted(.number.precision(.integerLength(2...)).grouping(.never)) }
        return (days < 0 ? "-" : "") + clock.prefix(seconds % 60 == 0 ? 2 : 3).joined(separator: ":")
    }

    /// "BC12" → 55.
    private static func column(_ reference: String) -> Int? {
        var column = 0
        for scalar in reference.unicodeScalars {
            guard ("A"..."Z").contains(scalar), column < 100_000 else { break }
            column = column * 26 + Int(scalar.value) - 64
        }
        return column > 0 ? column : nil
    }

    // MARK: Partes do arquivo

    private static func read(
        _ path: String, in archive: ZipArchive, start: @escaping (String, [String: String]) -> Void,
        text: @escaping (String) -> Void = { _ in }, end: @escaping (String) -> Void = { _ in }
    ) throws(TableImportError) {
        guard let data = try? archive.data(named: path), XMLEvents.read(data, start: start, text: text, end: end) else {
            throw .unreadable
        }
    }

    /// O resumo se reconhece pelas ligações, e não pelo nome, que muda com o idioma: todas levam ao começo de outra folha na notação
    /// `R1C1`, que o Excel não grava. Ele só tem texto: uma folha com números ou contas é da pessoa, mesmo com essas ligações. Uma folha grande não é o resumo e não é lida duas vezes.
    private static func isExportSummary(_ path: String, in archive: ZipArchive) -> Bool {
        guard let entry = archive.entry(named: path), entry.size < 1_000_000, let data = try? archive.data(for: entry) else { return false }
        var targets: [String] = []
        var hasValues = false
        var isNumber = false
        let isRead = XMLEvents.read(
            data,
            start: { name, attributes in
                switch name {
                case "hyperlink": targets.append(attributes["location"] ?? "")
                case "c": isNumber = attributes["t"] ?? "n" == "n"
                case "v": if isNumber { hasValues = true }
                case "f": hasValues = true
                default: break
                }
            },
            text: { _ in }, end: { _ in })
        return isRead && !hasValues && !targets.isEmpty && targets.allSatisfy { $0.hasSuffix("!R1C1") }
    }

    /// As ligações de um arquivo `.rels`, com o caminho já resolvido a partir da pasta do documento.
    private static func links(
        at path: String, folder: String, in archive: ZipArchive
    ) throws(TableImportError) -> [String: (type: String, path: String)] {
        guard archive.entry(named: path) != nil else { return [:] }
        var links: [String: (type: String, path: String)] = [:]
        try read(path, in: archive) { name, attributes in
            guard name == "Relationship", let id = attributes["Id"], let target = attributes["Target"] else { return }
            var parts = target.hasPrefix("/") ? [] : folder.split(separator: "/")
            for part in target.split(separator: "/") where part != "." {
                if part == ".." { _ = parts.popLast() } else { parts.append(part) }
            }
            links[id] = (attributes["Type"] ?? "", parts.joined(separator: "/"))
        }
        return links
    }

    private static func strings(at path: String, in archive: ZipArchive) throws(TableImportError) -> [String] {
        var strings: [String] = []
        var current = ""
        var isText = false
        var isPhonetic = false
        try read(path, in: archive) { name, _ in
            switch name {
            case "si": current = ""
            case "t": isText = true
            case "rPh": isPhonetic = true
            default: break
            }
        } text: { text in
            // `rPh` é a leitura em japonês escrita por cima do texto.
            if isText, !isPhonetic { current += text }
        } end: { name in
            switch name {
            // Limpo uma vez aqui, e não a cada célula que o cita.
            case "si": strings.append(clean(current))
            case "t": isText = false
            case "rPh": isPhonetic = false
            default: break
            }
        }
        return strings
    }

    private static func formats(at path: String, in archive: ZipArchive) throws(TableImportError) -> [CellFormat] {
        var codes = CellFormat.builtIn
        var identifiers: [Int] = []
        var isCellStyle = false
        try read(path, in: archive) { name, attributes in
            switch name {
            case "numFmt":
                if let id = attributes["numFmtId"].flatMap({ Int($0) }), let code = attributes["formatCode"] { codes[id] = code }
            case "cellXfs": isCellStyle = true
            case "xf": if isCellStyle { identifiers.append(attributes["numFmtId"].flatMap { Int($0) } ?? 0) }
            default: break
            }
        } end: { name in
            if name == "cellXfs" { isCellStyle = false }
        }
        // Milhares de estilos podem citar o mesmo formato: cada código é lido uma vez.
        var read: [Int: CellFormat] = [:]
        return identifiers.map { id in
            if let known = read[id] { return known }
            let format = CellFormat(code: codes[id] ?? "General")
            read[id] = format
            return format
        }
    }
}

/// O que um código de formato do Excel ("#,##0.00", "dd/mm/yyyy", "0.0%") diz do número da célula.
enum CellFormat: Equatable, Sendable {
    case number(TableSnapshot.NumberFormat)
    case date
    case time(isElapsed: Bool)
    /// "00000": o número é um código (CEP, matrícula), e os zeros da frente fazem parte dele.
    case code(digits: Int)

    /// Os códigos que o arquivo cita só pelo número.
    static let builtIn: [Int: String] = {
        var codes = [
            1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00", 9: "0%", 10: "0.00%", 18: "h:mm", 19: "h:mm:ss", 20: "h:mm", 21: "h:mm:ss",
            22: "d/m/yy h:mm", 37: "#,##0", 38: "#,##0", 39: "#,##0.00", 40: "#,##0.00", 41: "#,##0", 42: "$#,##0", 43: "#,##0.00",
            44: "$#,##0.00", 45: "mm:ss", 46: "[h]:mm:ss", 47: "mm:ss",
        ]
        for id in 5...8 { codes[id] = id < 7 ? "$#,##0" : "$#,##0.00" }
        for id in Array(14...17) + Array(27...36) + Array(50...58) { codes[id] = "d/m/yy" }
        return codes
    }()

    init(code: String) {
        // Só a primeira parte (os números positivos); o texto entre aspas ou colchetes é enfeite, menos a moeda.
        var pattern = ""
        var literal = ""
        var isElapsed = false
        var rest = code[...]
        scan: while let character = rest.popFirst() {
            switch character {
            case ";": break scan
            case "\"":
                literal += rest.prefix { $0 != "\"" }
                rest = rest.drop { $0 != "\"" }.dropFirst()
            case "[":
                let bracket = rest.prefix { $0 != "]" }
                rest = rest.drop { $0 != "]" }.dropFirst()
                if bracket.hasPrefix("$") {
                    // "$-409" é o dólar dos Estados Unidos; "$" com outro país segue a moeda do Mac.
                    literal += bracket == "$$-409" ? "US$" : bracket.dropFirst().prefix { $0 != "-" }
                } else if ["h", "hh", "m", "mm", "s", "ss"].contains(bracket.lowercased()) {
                    isElapsed = true
                    pattern += bracket.lowercased()
                }
            case "\\", "_", "*": _ = rest.popFirst()
            default: pattern.append(character)
            }
        }
        let lower = pattern.lowercased()
        if lower.contains("general") {
            self = .number(.init())
        } else if lower.contains(where: { "yd".contains($0) }) || lower.contains("mmm") {
            self = .date
        } else if lower.contains(where: { "hs".contains($0) }) || isElapsed {
            self = .time(isElapsed: isElapsed)
        } else if pattern.count > 1, literal.isEmpty, pattern.allSatisfy({ $0 == "0" }) {
            self = .code(digits: min(pattern.count, 30))
        } else {
            let decimals = pattern.split(separator: ".", maxSplits: 1).dropFirst().first?.prefix { "0#?".contains($0) }.count ?? 0
            let currency = TableText.currencyCode(inFormat: literal + pattern)
            let isPercent = pattern.contains("%")
            self = .number(
                .init(
                    style: isPercent ? .percent : currency == nil ? .decimal : .currency,
                    decimals: pattern.contains(where: { "0#?".contains($0) }) && !pattern.contains("/") && !pattern.contains("E")
                        ? decimals : nil,
                    usesGrouping: pattern.contains(","), currencyCode: isPercent ? nil : currency))
        }
    }
}
