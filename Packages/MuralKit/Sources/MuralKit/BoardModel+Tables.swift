import Foundation

extension BoardModel {
    /// Um arquivo do Excel com mais de uma planilha à vista, já lido, à espera da escolha da pessoa.
    public struct Workbook: Identifiable, Sendable {
        public let id = UUID()
        /// O nome do arquivo, sem a extensão.
        public let name: String
        public let file: SpreadsheetFile

        /// As planilhas que a pessoa vê no Excel; as ocultas só entram na contagem.
        public var visibleSheets: [SpreadsheetFile.Sheet] { file.sheets.filter { !$0.isHidden } }
        public var hiddenSheetCount: Int { file.sheets.count - visibleSheets.count }

        /// "Vendas – Janeiro": o nome da planilha entra porque o do arquivo não diz qual delas é.
        public func title(for sheet: SpreadsheetFile.Sheet) -> String { "\(name) – \(sheet.name)" }

        /// A leitura das células sai do ator principal: uma planilha no limite leva perto de um segundo.
        @concurrent
        public func table(from sheet: SpreadsheetFile.Sheet) async throws(TableImportError) -> TableImport {
            try file.table(from: sheet)
        }
    }

    enum TableFile {
        case table(BoardItem, warning: String?)
        case workbook(Workbook)
        /// Planilha válida sem dados visíveis (tudo oculto): não cria referência ao arquivo e informa o motivo.
        case rejected(reason: String)
        /// Tem extensão de planilha e não pôde ser lido: entra como qualquer arquivo, com o motivo.
        case unreadable(warning: String)
        case notATable
    }

    nonisolated static func readTable(at url: URL, parentID: UUID?) -> TableFile {
        let name = url.deletingPathExtension().lastPathComponent
        func table(_ read: TableImport) -> TableFile {
            .table(
                BoardItem(kind: .table, title: read.title ?? name, parentID: parentID, table: read.table), warning: read.omissionNotice)
        }
        do throws(TableImportError) {
            switch url.pathExtension.lowercased() {
            case "csv", "tsv":
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw .unreadable }
                return table(try TableText.table(fromCSV: data))
            case "xlsx", "xlsm":
                let workbook = Workbook(name: name, file: try SpreadsheetFile(url: url))
                if workbook.visibleSheets.count > 1 { return .workbook(workbook) }
                return table(try workbook.file.table(from: workbook.file.suggestedSheet))
            case "xls": throw .protectedOrLegacy
            case "numbers": throw .numbersDocument
            default: return .notATable
            }
        } catch .allHidden {
            return .rejected(reason: TableImportError.allHidden.localizedDescription)
        } catch {
            return .unreadable(warning: "\(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Põe no mural uma tabela lida (colada ou da planilha escolhida). O texto que estava sozinho acima dela é o título; sem ele,
    /// vale `title`. Avisa quando linhas ou colunas ficaram de fora.
    /// - Returns: o cartão criado; `nil` num mural só para ver.
    @discardableResult
    public func addTable(_ read: TableImport, title: String, into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard read.table.isValid else {
            lastError = Self.tableTooLarge
            return nil
        }
        let item = BoardItem(kind: .table, title: read.title ?? title, parentID: parentID, table: read.table)
        let created = insertBatch([item], anchor: anchor).first
        if created != nil { persist() }
        if let notice = read.omissionNotice { lastError = notice }
        return created
    }
}

extension TableImport {
    /// O que ficou de fora de uma tabela maior que o cartão; `nil` quando coube inteira.
    public var omissionNotice: String? {
        var parts: [String] = []
        if omittedRows > 0 {
            parts.append(
                String(localized: "\(omittedRows) linhas", bundle: #bundle, comment: "Quantas linhas de uma tabela ficaram de fora"))
        }
        if omittedColumns > 0 {
            parts.append(
                String(localized: "\(omittedColumns) colunas", bundle: #bundle, comment: "Quantas colunas de uma tabela ficaram de fora"))
        }
        var notices: [String] = []
        if !parts.isEmpty {
            notices.append(
                String(
                    localized: "Esta tabela é maior do que um cartão guarda. Ficaram de fora: \(parts.formatted(.list(type: .and))).",
                    bundle: #bundle,
                    comment: "Aviso ao colar ou abrir uma tabela grande. O valor é o que não entrou, como «345 linhas e 3 colunas»."))
        }
        if omittedHidden {
            notices.append(
                String(
                    localized: "As linhas e colunas ocultas na planilha ficaram de fora.", bundle: #bundle,
                    comment: "Aviso ao abrir um .xlsx que tem linhas ou colunas escondidas no Excel ou no Numbers."))
        }
        return notices.isEmpty ? nil : notices.joined(separator: " ")
    }
}

extension BoardModel {
    /// Mostra a tabela de um cartão como tabela ou como gráfico, com o gráfico dado. Os dados ficam como estão.
    /// - Returns: `false`, sem gravar, se o cartão não é de tabela, nada mudou ou o gráfico não cabe nas colunas dela.
    @discardableResult
    public func setChart(_ chart: TableSnapshot.Chart?, isShown: Bool, for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), var table = item.table else { return false }
        table.chart = chart
        table.showsChart = isShown
        guard table != item.table, chart?.fits(columnCount: table.columns.count) ?? !isShown else { return false }
        guard table.isValid else {
            lastError = String(
                localized: "O gráfico não mudou: esta tabela já está no tamanho máximo de um cartão. Use um título menor.", bundle: #bundle,
                comment: "Aviso ao salvar um gráfico numa tabela que não tem mais espaço para ele")
            return false
        }
        item.table = table
        board.update(item)
        persist()
        return true
    }

    /// Troca o conteúdo de uma tabela criada no mural. A que veio de uma planilha é só para ver.
    /// - Returns: `false`, sem gravar, se o cartão não é uma tabela dessas, nada mudou ou, com um aviso, o conteúdo passa dos limites.
    @discardableResult
    public func setTable(_ table: TableSnapshot, for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.table?.isNative == true, table.isNative, item.table != table else { return false }
        guard table.isValid else {
            lastError = Self.tableTooLarge
            return false
        }
        item.table = table
        board.update(item)
        persist()
        return true
    }

    private static var tableTooLarge: String {
        String(
            localized: "Esta tabela é grande demais para um cartão.", bundle: #bundle,
            comment: "Aviso quando uma tabela importada, colada ou editada ultrapassa o tamanho máximo de um cartão")
    }
}
