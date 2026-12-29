import AppKit
import MuralKit
import SwiftUI

/// Um arquivo com várias planilhas à espera da escolha, com o lugar do mural que a pessoa apontou ao soltar ou escolher o arquivo.
struct WorkbookChoice: Identifiable {
    let workbook: BoardModel.Workbook
    let folderID: UUID?
    let anchor: BoardPoint?

    var id: UUID { workbook.id }
}

/// O cartão como estava ao abrir o editor de gráfico: se ele sumir por baixo, a folha segue inteira e pode ser fechada.
struct ChartEditRequest: Identifiable {
    let id: UUID
    let title: String
    let table: TableSnapshot
    let chart: TableSnapshot.Chart
}

extension BoardWindowSession {
    /// Troca o desenho do cartão: na primeira vez, com o gráfico sugerido pelos dados. Uma entrada de desfazer.
    func showTable(asChart: Bool, for itemID: UUID) {
        guard let table = model?.item(id: itemID)?.table else { return }
        setChart(table.chart ?? (asChart ? table.suggestedChart() : nil), isShown: asChart, for: itemID)
    }

    func editChart(of itemID: UUID) {
        guard let item = model?.item(id: itemID), let table = item.table,
            let chart = table.chart ?? table.suggestedChart()
                ?? table.chartValueColumns.first.map({ .init(kind: .bar, category: nil, values: [$0]) })
        else { return }
        chartEditing = ChartEditRequest(id: itemID, title: item.title, table: table, chart: chart)
    }

    func setChart(_ chart: TableSnapshot.Chart?, isShown: Bool, for itemID: UUID) {
        guard !isClosed,
            recordUndo(
                isShown ? "Mudar Gráfico" : "Mostrar como Tabela", items: [itemID],
                { model?.setChart(chart, isShown: isShown, for: itemID) == true })
        else { return }
        captureBoardIfNeeded()
    }

    /// Muda uma tabela criada no mural, a partir de como ela está agora. Uma entrada de desfazer.
    func editTable(_ itemID: UUID, _ change: (inout TableSnapshot) -> Void) {
        commitCellDraft()
        guard !isClosed, canEdit, var table = model?.item(id: itemID)?.table else { return }
        change(&table)
        guard recordUndo("Editar Tabela", items: [itemID], { model?.setTable(table, for: itemID) == true }) else { return }
        captureBoardIfNeeded()
    }

    /// `false`, com um aviso, quando o texto não cabe numa célula: o rascunho anterior fica, e nada é cortado.
    @discardableResult
    func setCellDraft(_ draft: TableCellDraft?, for itemID: UUID) -> Bool {
        if let draft, draft.text.count > TableSnapshot.maximumTextCharacters {
            model?.lastError = String(
                localized: "Este texto é grande demais para uma célula. A célula ficou como estava.",
                comment: "Aviso ao colar ou digitar numa célula de tabela mais texto do que ela guarda")
            return false
        }
        cellDraft = canEdit ? draft.map { (itemID, $0) } : nil
        return true
    }

    /// O que está digitado na célula vira o valor dela. Também ao sair do app ou fechar a janela com o cursor ainda na célula.
    func commitCellDraft() {
        guard let (itemID, draft) = cellDraft else { return }
        cellDraft = nil
        editTable(itemID) { table in
            guard draft.place.exists(in: table) else { return }
            if let row = draft.place.row {
                table.setText(draft.text, row: row, column: draft.place.column)
            } else {
                table.rename(column: draft.place.column, to: draft.text)
            }
        }
    }

    /// Um cartão de tabela com entrada própria de desfazer. O texto acima da tabela é o título; sem ele vale `title`.
    @discardableResult
    func addTable(
        _ read: TableImport, title: String, into folderID: UUID?, at anchor: BoardPoint?, animation: Animation?
    ) -> Bool {
        guard canEdit, let model else { return false }
        guard let item = withAnimation(animation, { model.addTable(read, title: title, into: folderID, at: anchor) }) else { return false }
        recordCreation("Adicionar Tabela", items: [item.id])
        captureBoardIfNeeded()
        return true
    }

    /// Põe na fila os arquivos com várias planilhas; a janela pergunta por um de cada vez.
    func askForSheets(of workbooks: [BoardModel.Workbook], folderID: UUID?, anchor: BoardPoint?) {
        workbookChoices += workbooks.map { WorkbookChoice(workbook: $0, folderID: folderID, anchor: anchor) }
    }

    /// Fecha a pergunta da frente, com a planilha escolhida ou sem nenhuma.
    func finishChoice(_ choice: WorkbookChoice, adding read: (table: TableImport, sheet: SpreadsheetFile.Sheet)?, animation: Animation?) {
        workbookChoices.removeAll { $0.id == choice.id }
        guard let read else { return }
        addTable(
            read.table, title: choice.workbook.title(for: read.sheet), into: choice.folderID, at: choice.anchor, animation: animation)
    }

    /// Editar › Colar como Nota: o texto copiado entra como texto, mesmo quando parece uma tabela.
    func pasteAsNote(from pasteboard: NSPasteboard = .general) {
        guard acceptsNewContent else { return }
        importPastedText(pasteboard.string(forType: .string) ?? "", into: currentFolderID, at: visibleBoardAnchor)
    }
}
