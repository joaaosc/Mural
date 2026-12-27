import MuralKit
import SwiftUI

/// Pergunta qual planilha de um arquivo do Excel vira cartão, com o começo dela à vista.
struct WorkbookChoiceSheet: View {
    let workbook: BoardModel.Workbook
    let onCancel: () -> Void
    let onAdd: (TableImport, SpreadsheetFile.Sheet) -> Void

    @State private var selection: SpreadsheetFile.Sheet?
    /// A última leitura, com a planilha dela: por um instante depois da troca a leitura ainda é a da anterior.
    @State private var finished: (sheet: SpreadsheetFile.Sheet, result: Result<TableImport, TableImportError>)?

    init(
        workbook: BoardModel.Workbook, onCancel: @escaping () -> Void, onAdd: @escaping (TableImport, SpreadsheetFile.Sheet) -> Void
    ) {
        self.workbook = workbook
        self.onCancel = onCancel
        self.onAdd = onAdd
        _selection = State(initialValue: workbook.file.suggestedSheet)
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: ItemKind.table.creationSymbol,
                title: String(
                    localized: "Escolha a planilha", comment: "Título da folha que pergunta qual planilha de um arquivo do Excel entra"),
                subtitle: workbook.name)
            Divider()
            HStack(spacing: 0) {
                List(workbook.visibleSheets, id: \.self, selection: $selection) { Text($0.name) }
                    .frame(width: 180)
                    .accessibilityLabel("Planilhas")
                    .accessibilityIdentifier("workbook-sheets")
                Divider()
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Adicionar"), addID: "workbook-add", canAdd: imported != nil, onCancel: onCancel,
                onAdd: { if let imported, let selection { onAdd(imported, selection) } }
            ) {
                if workbook.hiddenSheetCount > 0 {
                    Text("\(workbook.hiddenSheetCount) planilhas ocultas no arquivo")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .integrationSheetSize()
        .task(id: selection) {
            guard let selection else { return }
            let result: Result<TableImport, TableImportError>
            do throws(TableImportError) { result = .success(try await workbook.table(from: selection)) } catch { result = .failure(error) }
            if !Task.isCancelled { finished = (selection, result) }
        }
        .accessibilityIdentifier("workbook-choice")
    }

    /// A leitura da planilha marcada; `nil` enquanto ela corre.
    private var reading: Result<TableImport, TableImportError>? { finished?.sheet == selection ? finished?.result : nil }

    private var imported: TableImport? { try? reading?.get() }

    @ViewBuilder
    private var preview: some View {
        switch reading {
        case .success(let read):
            TableCard(title: read.title ?? selection?.name ?? "", table: read.table)
                .frame(maxWidth: 420, maxHeight: 320)
                .padding(16)
        case .failure(let error):
            ContentUnavailableView {
                Label("Sem prévia", systemImage: "tablecells.badge.ellipsis")
            } description: {
                Text(error.localizedDescription)
            }
        case nil where selection == nil:
            ContentUnavailableView("Marque uma planilha", systemImage: "tablecells")
        case nil:
            ProgressView()
        }
    }
}
