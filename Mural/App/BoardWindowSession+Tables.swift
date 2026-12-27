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

extension BoardWindowSession {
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
