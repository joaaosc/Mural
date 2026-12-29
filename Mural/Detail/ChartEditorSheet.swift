import MuralKit
import SwiftUI

/// Editor do gráfico de um cartão de tabela, com o resultado ao lado. Nada muda no mural até "Salvar".
struct ChartEditorSheet: View {
    let cardTitle: String
    let table: TableSnapshot
    let onCancel: () -> Void
    let onSave: (TableSnapshot.Chart) -> Void
    /// Decidido ao abrir: perder a compra com a folha aberta não descarta o que já foi mudado.
    @State private var isComplete: Bool
    /// Sem o pacote, um gráfico completo recebido só troca de título e de unidade: qualquer outra mudança apagaria o que só ele faz.
    @State private var isLocked: Bool

    @State private var chart: TableSnapshot.Chart
    @State private var title: String
    @State private var unit: String
    @State private var invalidNumbers = Set<String>()

    init(
        cardTitle: String, table: TableSnapshot, chart: TableSnapshot.Chart, isUnlocked: Bool = NumberKitAccess.isUnlocked,
        onCancel: @escaping () -> Void, onSave: @escaping (TableSnapshot.Chart) -> Void
    ) {
        self.cardTitle = cardTitle
        self.table = table
        self.onCancel = onCancel
        self.onSave = onSave
        _isComplete = State(initialValue: isUnlocked)
        _isLocked = State(initialValue: chart.isExtended && !isUnlocked)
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
                form.frame(width: isComplete ? 320 : 280)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(edited.title ?? cardTitle).font(.headline).lineLimit(2)
                    TableChart(table: table, chart: edited, readsPointer: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(TableChart.spokenParts(of: table, edited).joined(separator: ", "))
                .accessibilityIdentifier("chart-preview")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Salvar"), addID: "chart-save", canAdd: fits && invalidNumbers.isEmpty,
                onCancel: onCancel,
                onAdd: { onSave(edited) }
            ) {
                if !invalidNumbers.isEmpty {
                    Text("Há um campo que não é número").font(.callout).foregroundStyle(.secondary)
                } else if (edited.title?.count ?? 0) > 1_000 || (edited.unit?.count ?? 0) > 100 {
                    Text("Título ou unidade longos demais").font(.callout).foregroundStyle(.secondary)
                } else if !fits {
                    Text("Confira os limites do eixo e o nome da linha de referência").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .integrationSheetSize(minWidth: 640, idealWidth: 720)
    }

    private var form: some View {
        Form {
            // Seis nomes não cabem lado a lado em nenhum dos idiomas.
            if isComplete { kindPicker } else if !isLocked { kindPicker.pickerStyle(.segmented) }
            if !isLocked { valuePicker }
            if chart.kind != .histogram, !isLocked {
                Picker(chart.kind == .scatter ? "Eixo horizontal" : "Nomes", selection: $chart.category) {
                    Text("Número da linha").tag(Int?.none)
                    ForEach(chart.kind == .scatter ? table.chartValueColumns : Array(table.columns.indices), id: \.self) {
                        Text(table.columnName($0)).tag(Optional($0))
                    }
                }
                .accessibilityIdentifier("chart-category")
            }
            TextField("Título", text: $title, prompt: Text(cardTitle))
                .accessibilityIdentifier("chart-title")
            TextField("Unidade", text: $unit)
                .accessibilityIdentifier("chart-unit")
            if isLocked {
                Text("Este gráfico usa funções extras. Aqui se mudam só o título e a unidade.").font(.callout).foregroundStyle(.secondary)
            }
            if isComplete { ChartCompleteForm(table: table, chart: $chart, invalid: $invalidNumbers) }
        }
        .formStyle(.grouped)
        // Na dispersão X também é medida: uma coluna de nomes deixaria o gráfico vazio.
        .onChange(of: chart.kind) { _, kind in
            guard kind == .scatter, chart.category.map({ table.columns[$0].kind == .number }) != true else { return }
            let numbers = table.chartValueColumns
            chart.category = numbers.count > 1 ? numbers[0] : nil
            if numbers.count > 1, chart.values == [numbers[0]] { chart.values = [numbers[1]] }
        }
        // A unidade acompanha a coluna enquanto for a sugerida; a que a pessoa escreveu fica.
        .onChange(of: chart.values) { old, new in
            guard let old = old.first, let new = new.first, unit == table.suggestedUnit(of: old) ?? "" else { return }
            unit = table.suggestedUnit(of: new) ?? ""
        }
    }

    private var kindPicker: some View {
        Picker("Tipo", selection: $chart.kind) {
            let basic = TableSnapshot.Chart.Kind.basic
            let kinds = isComplete ? TableSnapshot.Chart.Kind.allCases : basic
            ForEach(kinds, id: \.self) { Text($0.title).tag($0) }
        }
        .accessibilityIdentifier("chart-kind")
    }

    @ViewBuilder
    private var valuePicker: some View {
        if isComplete, chart.allowsSeveralValues, table.chartValueColumns.count > 1 {
            LabeledContent("Valores") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(table.chartValueColumns, id: \.self) { column in
                        Toggle(table.columnName(column), isOn: $chart[draws: column])
                            .toggleStyle(.checkbox)
                            // Sempre uma, no mínimo; além do máximo as cores não se distinguem.
                            .disabled(
                                chart.values == [column]
                                    || !chart.values.contains(column) && chart.values.count >= TableSnapshot.Chart.maximumSeries)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("chart-values")
        } else {
            Picker("Valores", selection: $chart.values) {
                ForEach(table.chartValueColumns, id: \.self) { Text(table.columnName($0)).tag([$0]) }
            }
            .accessibilityIdentifier("chart-values")
        }
    }

    private var fits: Bool { edited.isValid }

    private var edited: TableSnapshot.Chart {
        var edited = isLocked ? chart : chart.cleaned()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.title = title.isEmpty ? nil : title
        edited.unit = unit.isEmpty ? nil : unit
        return edited
    }
}

extension TableSnapshot.Chart {
    /// Marcar põe a série no lugar dela na tabela: a ordem de marcar não muda as cores.
    fileprivate subscript(draws column: Int) -> Bool {
        get { values.contains(column) }
        set { values = newValue ? (values + [column]).sorted() : values.filter { $0 != column } }
    }
}

#if DEBUG
#Preview("Editor de gráfico", traits: .fixedLayout(width: 720, height: 440)) {
    ChartEditorSheet(
        cardTitle: "Vendas de 2026", table: .preview, chart: .init(kind: .bar, category: 0, values: [1], unit: "R$"), onCancel: {},
        onSave: { _ in })
}

#Preview("Editor do gráfico completo", traits: .fixedLayout(width: 780, height: 620)) {
    var chart = TableSnapshot.Chart(kind: .scatter, category: 1, values: [2, 3])
    chart.trend = .linear
    return ChartEditorSheet(cardTitle: "Medidas", table: .measures, chart: chart, onCancel: {}, onSave: { _ in })
}
#endif
