import MuralKit
import SwiftUI

/// Um controle deslizante: o nome, a barra, o valor e, para quem edita, os limites dela.
struct PlotControlRow: View {
    let control: PlotSnapshot.Control
    /// Com `false`, arrastar mostra o efeito e nada é gravado.
    let canEdit: Bool
    let onChange: (Double) -> Void
    /// `true` ao começar a arrastar e `false` ao soltar.
    let onDragging: (Bool) -> Void
    let onRange: (PlotSnapshot.Interval) -> Void

    @State private var showsRange = false
    @State private var minimum: Double?
    @State private var maximum: Double?
    @State private var invalid = Set<String>()

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: control.name)
                .font(.body.italic())
                .frame(minWidth: 24, alignment: .trailing)
            Slider(
                value: Binding(
                    get: { control.value }, set: { onChange(PlotSnapshot.stepped($0, in: control.range)) }),
                in: control.range.minimum...control.range.maximum, onEditingChanged: onDragging
            )
            .accessibilityLabel(control.name)
            .accessibilityValue(PlotCurves.text(control.value))
            .accessibilityIdentifier("plot-control-\(control.name)")
            Text(PlotCurves.text(control.value))
                .monospacedDigit()
                .frame(minWidth: 56, alignment: .trailing)
            if canEdit {
                Button("Limites de \(control.name)", systemImage: "slider.horizontal.below.square.filled.and.square") { openRange() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .popover(isPresented: $showsRange) { rangeForm }
            }
        }
    }

    private func openRange() {
        minimum = control.range.minimum
        maximum = control.range.maximum
        showsRange = true
    }

    private var rangeForm: some View {
        Form {
            ChartNumberField("Mínimo", value: $minimum, invalid: $invalid, id: "plot-minimum")
            ChartNumberField("Máximo", value: $maximum, invalid: $invalid, id: "plot-maximum")
            Button("Aplicar") {
                if let range { onRange(range) }
                showsRange = false
            }
            .keyboardShortcut(.defaultAction)
            .disabled(range == nil)
        }
        .padding(16)
        .frame(width: 220)
    }

    private var range: PlotSnapshot.Interval? {
        guard let minimum, let maximum else { return nil }
        let range = PlotSnapshot.Interval(minimum: minimum, maximum: maximum)
        return range.isValid ? range : nil
    }
}
