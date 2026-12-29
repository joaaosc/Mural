import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Página da tabela. A que veio de uma planilha é só para ver: marcar e copiar linhas e ordenar a tela por uma coluna, sem mudar o
/// cartão. A criada no mural se edita aqui.
struct TableDetailView: View {
    let item: BoardItem
    let table: TableSnapshot
    let session: BoardWindowSession?

    @State private var selection = Set<TableSnapshot.Line.ID>()
    @State private var sortOrder: [TableSnapshot.LineOrder] = []
    /// As linhas na ordem pedida; `nil` na ordem da tabela. Guardadas para não ordenar de novo a cada linha marcada.
    @State private var sorted: [TableSnapshot.Line]?
    @State private var showsTotals = false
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
            if let chart = table.shownChart {
                if let chartTitle = chart.title, chartTitle != title {
                    Text(chartTitle).font(.headline).lineLimit(2)
                }
                TableChartPanel(title: chart.title ?? title, table: table, chart: chart)
            }
            HStack {
                Text(TableCard.sizeParts(of: table).joined(separator: " · "))
                    .foregroundStyle(.secondary)
                Spacer()
                if sorted != nil {
                    Button("Ordem original", systemImage: "arrow.uturn.backward") { sortOrder = [] }
                        .accessibilityIdentifier("table-original-order")
                }
                if NumberKitAccess.isUnlocked, TableTotals.hasNumbers(table) {
                    Button("Totais", systemImage: "sum") { showsTotals = true }
                        .popover(isPresented: $showsTotals, arrowEdge: .bottom) { TableTotals(table: table) }
                        .accessibilityIdentifier("table-totals-button")
                }
                Button("Editar Gráfico…", systemImage: "chart.bar.xaxis", action: { session?.editChart(of: item.id) })
                    .disabled(table.chart == nil && table.chartValueColumns.isEmpty)
                    .accessibilityIdentifier("table-edit-chart")
                if NumberKitAccess.isUnlocked, table.showsChart {
                    Button("Exportar Figura…", systemImage: "square.and.arrow.up") { session?.requestFigureExport(item.id) }
                        .accessibilityIdentifier("table-export-figure")
                }
            }
            if table.isNative {
                NativeTableEditor(
                    table: table, canEdit: session?.canEdit == true,
                    onDraft: { session?.setCellDraft($0, for: item.id) ?? true },
                    onCommit: { session?.commitCellDraft() },
                    onEdit: { session?.editTable(item.id, $0) })
            } else {
                readOnlyTable(lines)
            }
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
            showsTotals = false
        }
    }

    private var title: String { item.title }

    private func readOnlyTable(_ lines: [TableSnapshot.Line]) -> some View {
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

    /// As linhas marcadas, na ordem da tela, no formato que o Excel e o Numbers colam em células.
    private func copiedSelection(from lines: [TableSnapshot.Line]) -> NSItemProvider {
        NSItemProvider(object: table.tabSeparated(rows: lines.map(\.id).filter(selection.contains)) as NSString)
    }
}

/// O gráfico no alto da página. Numa view própria, marcar uma linha da tabela não refaz os pontos nem a descrição falada.
private struct TableChartPanel: View {
    let title: String
    let table: TableSnapshot
    let chart: TableSnapshot.Chart

    var body: some View {
        TableChart(table: table, chart: chart, readsPointer: true)
            .frame(minHeight: 180, idealHeight: 280, maxHeight: 320)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TableChart.spokenParts(of: table, chart).joined(separator: ", "))
            .accessibilityChartDescriptor(TableChartDescriptor(title: title, table: table, chart: chart))
            .accessibilityIdentifier("table-chart")
    }
}

#if DEBUG
#Preview("Página da tabela", traits: .fixedLayout(width: 900, height: 600)) {
    TableDetailView(item: BoardItem(kind: .table, title: "Vendas de 2026", table: .preview), table: .preview, session: nil)
}
#endif
