import MuralKit
import SwiftUI

/// Página da função: as curvas, os controles que se arrastam e, para quem pode criar, as contas e a janela do gráfico.
/// Quem só vê também arrasta, sem gravar nada.
struct PlotDetailView: View {
    let item: BoardItem
    let session: BoardWindowSession?

    /// O que está na tela. O mural só muda ao soltar o controle ou ao sair do campo.
    @State private var plot: PlotSnapshot
    /// A altura do gráfico ao começar a arrastar; `nil` parado.
    @State private var held: PlotSnapshot.Interval?
    @State private var isDragging = false
    @State private var invalid = Set<String>()
    @Environment(\.readingLayout) private var layout

    init(item: BoardItem, plot: PlotSnapshot, session: BoardWindowSession?) {
        self.item = item
        self.session = session
        _plot = State(initialValue: plot)
    }

    private var canEdit: Bool { session?.canEdit == true && NumberKitAccess.isUnlocked }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                if !item.title.isEmpty {
                    Text(item.title)
                        .detailFont(.title, weight: .bold)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                if canEdit {
                    Button("Exportar Figura…", systemImage: "square.and.arrow.up") { session?.requestFigureExport(item.id) }
                        .accessibilityIdentifier("plot-export-figure")
                }
            }
            PlotCurves(plot: plot, heldVertical: held.map { hold($0) }, readsPointer: true)
                .frame(minHeight: 220, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PlotCurves.spokenParts(of: plot).joined(separator: ", "))
                .accessibilityChartDescriptor(PlotCurvesDescriptor(title: item.title, plot: plot))
                .accessibilityIdentifier("plot-chart")
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    controls
                    Divider()
                    if canEdit {
                        PlotExpressionList(plot: $plot, onCommit: commit)
                        PlotWindowForm(plot: $plot, invalid: $invalid, onCommit: commit)
                    } else {
                        ForEach(Array(plot.expressions.enumerated()), id: \.offset) { _, expression in
                            Text(verbatim: "y = \(expression)").monospaced().textSelection(.enabled)
                        }
                    }
                }
                .padding(.trailing, 12)
            }
            .frame(maxHeight: 260)
        }
        .frame(maxWidth: layout.pdfWidth)
        .padding(.top, 64 + FloatingToolbar.compactControlHeight + 12)
        .padding(.bottom, 80)
        .padding(.horizontal, ReadingLayout.sideMargin)
        // Desfazer e iCloud trocam a função por baixo.
        .onChange(of: item.plot) { _, saved in
            if let saved, saved != plot { plot = saved }
        }
        .onChange(of: plot) { _, edited in
            if canEdit { session?.setPlotDraft(edited == item.plot ? nil : edited, for: item.id) }
        }
        .onDisappear(perform: commit)
    }

    @ViewBuilder
    private var controls: some View {
        ForEach(plot.controls, id: \.name) { control in
            PlotControlRow(
                control: control, canEdit: canEdit,
                onChange: {
                    plot.setValue($0, of: control.name)
                    // Pelo teclado e pelo VoiceOver não há "soltar".
                    if !isDragging { commit() }
                },
                onDragging: {
                    isDragging = $0
                    held = $0 ? plot.vertical ?? plot.suggestedVertical() : nil
                    if !$0 { commit() }
                },
                onRange: {
                    plot.setRange($0, of: control.name)
                    commit()
                })
        }
        if !canEdit, !plot.controls.isEmpty {
            Text("Arraste para ver o efeito. O mural não muda.").font(.callout).foregroundStyle(.secondary)
        }
    }

    /// Só cresce enquanto se arrasta: a curva que sai da janela continua à vista, e o eixo não pula a cada passo.
    private func hold(_ start: PlotSnapshot.Interval) -> PlotSnapshot.Interval {
        guard let now = plot.suggestedVertical() else { return start }
        return .init(minimum: min(start.minimum, now.minimum), maximum: max(start.maximum, now.maximum))
    }

    /// O rascunho vai junto: quem muda e grava na mesma ação chega aqui antes de `onChange(of: plot)`.
    private func commit() {
        // Sem a compra não há rascunho novo, mas o que já existia ainda é gravado.
        if canEdit { session?.setPlotDraft(plot == item.plot ? nil : plot, for: item.id) }
        session?.commitPageDrafts()
    }
}

#if DEBUG
#Preview("Página da função", traits: .fixedLayout(width: 900, height: 700)) {
    PlotDetailView(item: BoardItem(kind: .plot, title: "Onda", plot: .starter), plot: .starter, session: nil)
}
#endif
