import MuralKit
import SwiftUI

/// O trecho de X e de Y que o gráfico mostra.
struct PlotWindowForm: View {
    @Binding var plot: PlotSnapshot
    @Binding var invalid: Set<String>
    let onCommit: () -> Void

    @State private var fields: Fields

    /// Os quatro números como estão nos campos: o par só vale quando os dois lados fazem sentido juntos.
    private struct Fields: Equatable {
        var left: Double?
        var right: Double?
        var bottom: Double?
        var top: Double?

        init(_ plot: PlotSnapshot) {
            left = plot.horizontal.minimum
            right = plot.horizontal.maximum
            bottom = plot.vertical?.minimum
            top = plot.vertical?.maximum
        }

        var horizontal: PlotSnapshot.Interval? { Self.interval(left, right) }
        var vertical: PlotSnapshot.Interval? { Self.interval(bottom, top) }

        var isReversed: Bool { left != nil && right != nil && horizontal == nil || bottom != nil && top != nil && vertical == nil }

        private static func interval(_ low: Double?, _ high: Double?) -> PlotSnapshot.Interval? {
            guard let low, let high else { return nil }
            let interval = PlotSnapshot.Interval(minimum: low, maximum: high)
            return interval.isValid ? interval : nil
        }
    }

    init(plot: Binding<PlotSnapshot>, invalid: Binding<Set<String>>, onCommit: @escaping () -> Void) {
        _plot = plot
        _invalid = invalid
        self.onCommit = onCommit
        _fields = State(initialValue: Fields(plot.wrappedValue))
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                Text("Eixo horizontal")
                ChartNumberField("Mínimo", value: $fields.left, invalid: $invalid, id: "plot-left", onLeave: onCommit).frame(width: 110)
                ChartNumberField("Máximo", value: $fields.right, invalid: $invalid, id: "plot-right", onLeave: onCommit).frame(width: 110)
            }
            GridRow {
                Text("Eixo vertical")
                ChartNumberField("Mínimo", value: $fields.bottom, invalid: $invalid, id: "plot-bottom", onLeave: onCommit).frame(width: 110)
                ChartNumberField("Máximo", value: $fields.top, invalid: $invalid, id: "plot-top", onLeave: onCommit).frame(width: 110)
            }
            if fields.isReversed {
                GridRow {
                    Text("O mínimo precisa ser menor que o máximo").font(.callout).foregroundStyle(.secondary).gridCellColumns(3)
                }
            }
        }
        .labelsHidden()
        .onSubmit(onCommit)
        .onChange(of: fields) {
            if let horizontal = fields.horizontal { plot.horizontal = horizontal }
            // Um lado só, ou um par trocado a caminho do certo, não muda nada; os dois vazios voltam ao automático.
            if let vertical = fields.vertical {
                plot.vertical = vertical
            } else if fields.bottom == nil, fields.top == nil, invalid.isDisjoint(with: ["plot-bottom", "plot-top"]) {
                plot.vertical = nil
            }
        }
        .onChange(of: plot.horizontal) { _, new in
            if fields.horizontal != new { (fields.left, fields.right) = (new.minimum, new.maximum) }
        }
        .onChange(of: plot.vertical) { _, new in
            // Desfazer pode voltar ao automático: os números de antes não podem ficar nos campos e valer de novo.
            if fields.vertical != new { (fields.bottom, fields.top) = (new?.minimum, new?.maximum) }
        }
        .help("Sem os dois limites, o eixo vertical se ajusta às curvas.")
    }
}
