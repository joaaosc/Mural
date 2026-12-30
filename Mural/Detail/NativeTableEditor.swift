import MuralKit
import SwiftUI

/// A tabela criada no mural, editada célula a célula: Tab vai para o lado, Return desce (e cria a linha que falta), Esc desiste. O número
/// da linha e a seta da coluna abrem os menus de inserir e apagar.
struct NativeTableEditor: View {
    let table: TableSnapshot
    let canEdit: Bool
    /// O texto sob o cursor, a cada tecla: a sessão o guarda para o fechamento da janela não o perder. `false` recusa o texto.
    let onDraft: (TableCellDraft?) -> Bool
    /// A pessoa saiu da célula: o rascunho vira valor.
    let onCommit: () -> Void
    /// Muda a tabela como ela está no mural agora, já com o rascunho: a desta view pode ser a de um instante atrás.
    let onEdit: ((inout TableSnapshot) -> Void) -> Void

    @FocusState private var focus: TableCellDraft.Place?

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(table.rows.indices, id: \.self) { row in
                            line(row, scroller: scroller).id(row)
                        }
                    } header: {
                        header(scroller: scroller)
                    }
                }
                .frame(width: Self.gutterWidth + CGFloat(table.columns.count) * Self.columnWidth)
            }
            .background(.background, in: .rect(cornerRadius: 12))
            .clipShape(.rect(cornerRadius: 12))
        }
        .disabled(!canEdit)
        .task {
            // Só a recém-criada: quem abre uma tabela pronta quer ler. O foco pedido durante a animação da página não pega.
            guard canEdit, table == .blank() else { return }
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            if focus == nil { focus = .init(row: nil, column: 0) }
        }
        .onDisappear(perform: onCommit)
        .accessibilityIdentifier("native-table")
    }

    static let gutterWidth: CGFloat = 40
    static let columnWidth: CGFloat = 150
    static let rowHeight: CGFloat = 30

    private func header(scroller: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.gutterWidth)
            ForEach(table.columns.indices, id: \.self) { column in
                HStack(spacing: 2) {
                    field(.init(row: nil, column: column), scroller: scroller)
                        .fontWeight(.semibold)
                    Menu("Coluna \(table.columnName(column))", systemImage: "chevron.down") {
                        Button("Inserir Coluna Antes") { onEdit { $0.insertColumn(at: column) } }
                            .disabled(!table.canInsertColumn)
                        Button("Inserir Coluna Depois") { onEdit { $0.insertColumn(at: column + 1) } }
                            .disabled(!table.canInsertColumn)
                        Divider()
                        Button("Apagar Coluna", role: .destructive) { onEdit { $0.removeColumn(at: column) } }
                            .disabled(table.columns.count == 1 || isDrawnByLockedChart(column))
                    }
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .padding(.trailing, 6)
                }
                .frame(width: Self.columnWidth, height: Self.rowHeight)
                .overlay(alignment: .leading) { Divider() }
            }
        }
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Sem o pacote, apagar a coluna levaria junto um gráfico que a pessoa não conseguiria refazer.
    private func isDrawnByLockedChart(_ column: Int) -> Bool {
        guard !NumberKitAccess.isUnlocked, let chart = table.chart, chart.isExtended else { return false }
        return chart.uses(column)
    }

    private func line(_ row: Int, scroller: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            Menu {
                Button("Inserir Linha Acima") { onEdit { $0.insertRow(at: row) } }
                    .disabled(!table.canInsertRow)
                Button("Inserir Linha Abaixo") { onEdit { $0.insertRow(at: row + 1) } }
                    .disabled(!table.canInsertRow)
                Divider()
                Button("Apagar Linha", role: .destructive) { onEdit { $0.removeRow(at: row) } }
                    .disabled(table.rows.count == 1)
            } label: {
                Text(row + 1, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: Self.gutterWidth, height: Self.rowHeight)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("Linha \(row + 1)")
            ForEach(table.columns.indices, id: \.self) { column in
                field(.init(row: row, column: column), scroller: scroller)
                    .frame(width: Self.columnWidth, height: Self.rowHeight)
                    .overlay(alignment: .leading) { Divider() }
            }
        }
        .overlay(alignment: .bottom) { Divider() }
    }

    private func field(_ place: TableCellDraft.Place, scroller: ScrollViewProxy) -> some View {
        NativeTableField(
            text: place.text(in: table),
            label: place.label(in: table),
            prompt: place.row == nil ? table.columnName(place.column) : "",
            isTrailing: table.columns[place.column].kind == .number,
            place: place, focus: $focus, onDraft: onDraft, onCommit: onCommit,
            onReturn: { moveDown(from: place, scroller: scroller) },
            onMove: { rows in
                let row = (place.row ?? -1) + rows
                guard (-1..<table.rows.count).contains(row) else { return }
                if row >= 0 { scroller.scrollTo(row) }
                focus = .init(row: row < 0 ? nil : row, column: place.column)
            })
    }

    /// Return: a célula de baixo. Na última linha, cria mais uma, como nas planilhas.
    private func moveDown(from place: TableCellDraft.Place, scroller: ScrollViewProxy) {
        onCommit()
        let next = (place.row ?? -1) + 1
        if next == table.rows.count { onEdit { $0.insertRow(at: next) } }
        guard next < table.rows.count || table.canInsertRow else { return }
        scroller.scrollTo(next)
        // A linha nova só existe na tela depois desta atualização.
        Task { focus = .init(row: next, column: place.column) }
    }

}

#if DEBUG
#Preview("Tabela criada no mural", traits: .fixedLayout(width: 700, height: 300)) {
    var table = TableSnapshot.blank(rows: 4, columns: 4)
    for (column, name) in ["Item", "Preço", "Data"].enumerated() { table.rename(column: column, to: name) }
    table.setText("Mesa", row: 0, column: 0)
    table.setText("1.250,50", row: 0, column: 1)
    return NativeTableEditor(table: table, canEdit: true, onDraft: { _ in true }, onCommit: {}, onEdit: { _ in }).padding(20)
}
#endif
