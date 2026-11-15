import MuralExtensions
import SwiftUI

/// Imagem da nuvem: a mesma view vai para a janela e, pelo `ImageRenderer`, para o cartão guardado no mural.
struct WordCloudImage: View {
    let words: [WeightedWord]
    var body: some View {
        WordFlow(spacing: 10) {
            ForEach(WordCloudLayout.sizes(words)) { item in
                Text(item.word).font(.system(size: item.size, weight: .medium))
            }
        }
        .padding(24)
        .frame(width: 600)
        .background(.white)
        .foregroundStyle(.black)
    }
}

private struct WordFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 552
        return CGSize(width: width, height: positions(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(subviews, width: bounds.width)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + layout.points[index].x, y: bounds.minY + layout.points[index].y),
                proposal: .unspecified)
        }
    }

    private func positions(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (points, y + rowHeight)
    }
}

#if DEBUG
#Preview("Nuvem de Palavras") {
    WordCloudImage(
        words: WordCloudLayout.ordered([
            WeightedWord(word: "mural", weight: 12), WeightedWord(word: "viagem", weight: 7),
            WeightedWord(word: "praia", weight: 5), WeightedWord(word: "roteiro", weight: 3),
            WeightedWord(word: "museu", weight: 2), WeightedWord(word: "café", weight: 1),
        ]))
}
#endif
