import SwiftUI

/// Camada da página da pasta: cada subview vai para o quadro que `placedFrame(_:)` lhe deu (calculado dos dados por
/// `FolderPageGeometry`). Não mede os filhos, então o tamanho não depende deles e não há laço de medição: a largura vem só de
/// fora (a rolagem) e a altura é a do arranjo.
struct PlacedFramesLayout: Layout {
    /// Altura da camada, vinda do arranjo.
    var height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 900, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let frame = subview[PlacedFrameKey.self]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

private nonisolated struct PlacedFrameKey: LayoutValueKey {
    static let defaultValue = CGRect.zero
}

extension View {
    /// Quadro do filho dentro de `PlacedFramesLayout`, relativo ao canto da camada.
    func placedFrame(_ frame: CGRect) -> some View {
        layoutValue(key: PlacedFrameKey.self, value: frame)
    }
}
