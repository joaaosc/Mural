import MuralKit
import SwiftUI

/// Editor do gráfico de um cartão de tabela, com o resultado ao lado. Nada muda no mural até "Salvar".
struct ChartEditorSheet: View {
    let cardTitle: String
    let table: TableSnapshot
    let onCancel: () -> Void
    let onSave: (TableSnapshot.Chart) -> Void

    @State private var chart: TableSnapshot.Chart
    @State private var title: String
    @State private var unit: String

    init(
        cardTitle: String, table: TableSnapshot, chart: TableSnapshot.Chart, onCancel: @escaping () -> Void,
        onSave: @escaping (TableSnapshot.Chart) -> Void
    ) {
        self.cardTitle = cardTitle
        self.table = table
        self.onCancel = onCancel
        self.onSave = onSave
        _chart = State(initialValue: chart)
        _title = State(initialValue: chart.title ?? "")
        _unit = State(initialValue: chart.unit ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "chart.bar.xaxis", title: String(localized: "Editar Gráfico", comment: "Título do editor de gráfico"),
                subtitle: cardTitle.isEmpty ? ItemKind.table.creationTitle : cardTitle)
            Divider()
            HStack(spacing: 0) {
                form.frame(width: 280)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(edited.title ?? cardTitle).font(.headline).lineLimit(2)
                    TableChart(table: table, chart: edited)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(TableChart.spokenParts(of: table, edited).joined(separator: ", "))
                .accessibilityIdentifier("chart-preview")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Salvar"), addID: "chart-save", canAdd: fits,
                onCancel: onCancel,
                onAdd: { onSave(edited) }
            ) {
                if !fits { Text("Título ou unidade longos demais").font(.callout).foregroundStyle(.secondary) }
            }
        }
        .integrationSheetSize(minWidth: 640, idealWidth: 720)
        .accessibilityIdentifier("chart-editor")
    }

    private var form: some View {
        Form {
            Picker("Tipo", selection: $chart.kind) {
                ForEach(TableSnapshot.Chart.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("chart-kind")
            Picker("Valores", selection: $chart.values) {
                ForEach(table.chartValueColumns, id: \.self) { Text(table.columnName($0)).tag([$0]) }
            }
            .accessibilityIdentifier("chart-values")
            Picker("Nomes", selection: $chart.category) {
                Text("Número da linha").tag(Int?.none)
                ForEach(table.columns.indices, id: \.self) { Text(table.columnName($0)).tag(Optional($0)) }
            }
            .accessibilityIdentifier("chart-category")
            TextField("Título", text: $title, prompt: Text(cardTitle))
                .accessibilityIdentifier("chart-title")
            TextField("Unidade", text: $unit)
                .accessibilityIdentifier("chart-unit")
        }
        .formStyle(.grouped)
        // A unidade acompanha a coluna enquanto for a sugerida; a que a pessoa escreveu fica.
        .onChange(of: chart.values) { old, new in
            guard let old = old.first, let new = new.first, unit == table.suggestedUnit(of: old) ?? "" else { return }
            unit = table.suggestedUnit(of: new) ?? ""
        }
    }

    private var fits: Bool { (edited.title?.count ?? 0) <= 1_000 && (edited.unit?.count ?? 0) <= 100 }

    private var edited: TableSnapshot.Chart {
        var edited = chart
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.title = title.isEmpty ? nil : title
        edited.unit = unit.isEmpty ? nil : unit
        return edited
    }
}

#if DEBUG
#Preview("Editor de gráfico", traits: .fixedLayout(width: 720, height: 440)) {
    ChartEditorSheet(
        cardTitle: "Vendas de 2026", table: .preview, chart: .init(kind: .bar, category: 0, values: [1], unit: "R$"), onCancel: {},
        onSave: { _ in })
}
#endif
