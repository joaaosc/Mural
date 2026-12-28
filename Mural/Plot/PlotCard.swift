import MuralKit
import SwiftUI

/// Cartão de função: o título, as curvas e as contas. Os controles ficam na página: no mural, arrastar move o cartão.
struct PlotCard: View {
    let title: String
    let plot: PlotSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !title.isEmpty {
                Text(title).font(CardType.title).lineLimit(1)
            }
            PlotCurves(plot: plot).font(CardType.caption)
            PlotLegend(plot: plot).font(CardType.caption)
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

#if DEBUG
#Preview("Cartão de função", traits: .fixedLayout(width: 320, height: 300)) {
    PlotCard(title: "Onda", plot: .starter).frame(width: 280, height: 260).padding(20)
}
#endif
