import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Página da tabela, só para ver: marcar e copiar linhas e ordenar a tela por uma coluna. A ordem não muda o cartão.
struct TableDetailView: View {
    let title: String
    let table: TableSnapshot

    @State private var selection = Set<TableSnapshot.Line.ID>()
    @State private var sortOrder: [TableSnapshot.LineOrder] = []
    /// As linhas na ordem pedida; `nil` na ordem da tabela. Guardadas para não ordenar de novo a cada linha marcada.
    @State private var sorted: [TableSnapshot.Line]?
    @Environment(\.readingLayout) private var layout

    var body: some View {
        // Quando a tabela é trocada por baixo, este corpo roda antes de `onChange` limpar a ordem: linhas com outras colunas não servem.
        let lines = sorted.flatMap { $0.first?.cells.count == table.columns.count ? $0 : nil } ?? table.lines
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty {
                Text(title)
                    .detailFont(.title, weight: .bold)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack {
                Text(TableCard.sizeParts(of: table).joined(separator: " · "))
                    .foregroundStyle(.secondary)
                Spacer()
                if sorted != nil {
                    Button("Ordem original", systemImage: "arrow.uturn.backward") { sortOrder = [] }
                        .accessibilityIdentifier("table-original-order")
                }
            }
            Table(lines, selection: $selection, sortOrder: $sortOrder) {
                TableColumnForEach(table.columns.indices, id: \.self) { column in
                    TableColumn(table.columnName(column), sortUsing: TableSnapshot.LineOrder(column: column)) { line in
                        Text(TableSnapshot.text(line.cells[column], format: table.columns[column].format))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .width(min: 60, ideal: table.columns[column].kind == .text ? 180 : 110)
                    .alignment(table.columns[column].kind == .number ? .trailing : .leading)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .onCopyCommand(perform: selection.isEmpty ? nil : { [copiedSelection(from: lines)] })
            .accessibilityIdentifier("table-detail")
        }
        .frame(maxWidth: layout.pdfWidth)
        // A página começa abaixo dos controles flutuantes, como a do PDF: a tabela rola dentro do próprio quadro.
        .padding(.top, 64 + FloatingToolbar.compactControlHeight + 12)
        .padding(.bottom, 80)
        .padding(.horizontal, ReadingLayout.sideMargin)
        .onChange(of: sortOrder) { _, order in
            sorted = order.isEmpty ? nil : table.lines.sorted(using: order)
        }
        // A tabela trocada por baixo (desfazer, iCloud) pode ter outras linhas e colunas.
        .onChange(of: table) {
            sortOrder = []
            sorted = nil
            selection = []
        }
    }

    /// As linhas marcadas, na ordem da tela, no formato que o Excel e o Numbers colam em células.
    private func copiedSelection(from lines: [TableSnapshot.Line]) -> NSItemProvider {
        NSItemProvider(object: table.tabSeparated(rows: lines.map(\.id).filter(selection.contains)) as NSString)
    }
}

#if DEBUG
#Preview("Página da tabela", traits: .fixedLayout(width: 900, height: 600)) {
    TableDetailView(title: "Vendas de 2026", table: .preview)
}
#endif
