import MuralKit
import NumberKit
import SwiftUI

/// As escolhas do gráfico completo. Só aparece o que o tipo escolhido usa.
struct ChartCompleteForm: View {
    let table: TableSnapshot
    @Binding var chart: TableSnapshot.Chart
    @Binding var invalid: Set<String>

    var body: some View {
        if chart.allowsStacking || chart.allowsOrder {
            Section("Barras e áreas") {
                if chart.allowsStacking {
                    Picker("Séries", selection: $chart.stacking) {
                        Text(chart.kind == .area ? "Sobrepostas" : "Lado a lado").tag(TableSnapshot.Chart.Stacking?.none)
                        Text("Empilhadas").tag(Optional(TableSnapshot.Chart.Stacking.total))
                        Text("Em porcentagem").tag(Optional(TableSnapshot.Chart.Stacking.percent))
                    }
                    .accessibilityIdentifier("chart-stacking")
                }
                if chart.allowsOrder {
                    Picker("Ordem", selection: $chart.order) {
                        Text("Da tabela").tag(TableSnapshot.Chart.Order?.none)
                        Text("Maior primeiro").tag(Optional(TableSnapshot.Chart.Order.descending))
                        Text("Menor primeiro").tag(Optional(TableSnapshot.Chart.Order.ascending))
                    }
                    .accessibilityIdentifier("chart-order")
                }
            }
        }
        if chart.allowsTrend {
            Section {
                Picker("Tendência", selection: $chart.trend) {
                    Text("Nenhuma").tag(TableSnapshot.Chart.Trend?.none)
                    ForEach(TableSnapshot.Chart.Trend.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .accessibilityIdentifier("chart-trend")
            }
        }
        if chart.allowsTrend {
            Section("Função por cima dos pontos") {
                TextField("y =", text: $chart.overlayExpression, prompt: Text(verbatim: "a*x + b"))
                    .monospaced()
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("chart-overlay")
                if let overlay = chart.overlay {
                    if let note = PlotExpressionList.note(overlay.expressions[0]) {
                        Text(note).font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(overlay.controls, id: \.name) { control in
                        PlotControlRow(
                            control: control, canEdit: true,
                            onChange: { chart.overlay?.setValue($0, of: control.name) }, onDragging: { _ in },
                            onRange: { chart.overlay?.setRange($0, of: control.name) })
                    }
                }
            }
        }
        if chart.allowsErrors {
            Section("Margem de erro") {
                ForEach(chart.values, id: \.self) { column in
                    Picker(
                        chart.values.count > 1 ? table.columnName(column) : String(localized: "Coluna"), selection: $chart[error: column]
                    ) {
                        Text("Nenhuma").tag(Int?.none)
                        ForEach(table.chartValueColumns.filter { $0 != column }, id: \.self) {
                            Text(table.columnName($0)).tag(Optional($0))
                        }
                    }
                    .accessibilityIdentifier("chart-error-\(column)")
                }
            }
        }
        if chart.kind == .scatter {
            Section("Eixo horizontal") { axis($chart[axis: \.horizontalAxis], id: "chart-x") }
        }
        if chart.allowsVerticalLimits {
            Section("Eixo vertical") { axis($chart[axis: \.verticalAxis], id: "chart-y") }
        }
        if chart.allowsReference {
            Section("Linha de referência") {
                ChartNumberField("Valor", value: $chart.referenceValue, invalid: $invalid, id: "chart-reference")
                if chart.reference != nil {
                    TextField("Nome", text: $chart.referenceLabel)
                        .accessibilityIdentifier("chart-reference-label")
                }
            }
        }
    }

    @ViewBuilder
    private func axis(_ axis: Binding<TableSnapshot.Chart.Axis>, id: String) -> some View {
        ChartNumberField("Mínimo", value: axis.minimum, invalid: $invalid, id: "\(id)-minimum")
        ChartNumberField("Máximo", value: axis.maximum, invalid: $invalid, id: "\(id)-maximum")
        if chart.allowsLogarithm {
            Toggle("Escala logarítmica", isOn: axis.isLogarithmic)
                .accessibilityIdentifier("\(id)-logarithmic")
        }
    }
}

extension TableSnapshot.Chart {
    // O que é opcional no arquivo tem sempre um valor no formulário; `cleaned()` devolve o vazio a `nil` ao salvar.

    fileprivate subscript(axis path: WritableKeyPath<Self, Axis?>) -> Axis {
        get { self[keyPath: path] ?? Axis() }
        set { self[keyPath: path] = newValue == Axis() ? nil : newValue }
    }

    fileprivate subscript(error column: Int) -> Int? {
        get { errors?[column] }
        set {
            var errors = errors ?? [:]
            errors[column] = newValue
            self.errors = errors.isEmpty ? nil : errors
        }
    }

    /// O editor mexe numa função só; as outras que um arquivo trouxer continuam.
    fileprivate var overlayExpression: String {
        get { overlay?.expressions.first ?? "" }
        set {
            guard newValue.utf8.count <= MathExpression.maximumBytes else { return }
            if newValue.isEmpty, (overlay?.expressions.count ?? 0) <= 1 {
                overlay = nil
            } else if overlay == nil {
                overlay = PlotSnapshot(expressions: [newValue])
            } else {
                overlay?.expressions[0] = newValue
                overlay?.updateControls()
            }
        }
    }

    fileprivate var referenceValue: Double? {
        get { reference?.value }
        set { reference = newValue.map { Reference(value: $0, label: reference?.label) } }
    }

    fileprivate var referenceLabel: String {
        get { reference?.label ?? "" }
        set { reference?.label = newValue.isEmpty ? nil : newValue }
    }
}

extension TableSnapshot.Chart.Trend {
    var title: LocalizedStringKey {
        switch self {
        case .linear: "Reta"
        case .quadratic: "Polinômio de grau 2"
        case .cubic: "Polinômio de grau 3"
        case .quartic: "Polinômio de grau 4"
        case .exponential: "Exponencial"
        case .power: "Potência"
        case .logarithmic: "Logarítmica"
        }
    }
}
