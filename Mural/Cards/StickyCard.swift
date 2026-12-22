import MuralKit
import SwiftUI

/// A letra cresce menos que o papel para a nota ampliada mostrar mais texto.
struct StickyCard: View {
    let text: String
    let color: StickyColor?

    @Environment(\.boardContentScale) private var contentScale

    static func fontSize(scale: CGFloat) -> CGFloat {
        min(16, max(CardType.captionSize, CardType.bodySize * scale.squareRoot()))
    }

    var body: some View {
        Text(text)
            .font(.system(size: Self.fontSize(scale: contentScale), weight: .medium, design: .rounded))
            .foregroundStyle(Theme.stickyInk)
            .padding(min(14, 10 * contentScale))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.sticky(color), in: .rect(cornerRadius: Theme.stickyCorner))
            .cardShadow()
    }
}

#if DEBUG
#Preview {
    HStack(spacing: 20) {
        StickyCard(text: "The idea is this: make every room feel like the garden is inside it.", color: .pink)
        StickyCard(text: "Don't forget: warm light only.", color: .orange)
    }
    .frame(width: 260, height: 110)
    .padding(40)
    .background(Theme.canvas)
}

#Preview("Com cor", traits: .fixedLayout(width: 360, height: 130)) {
    HStack(spacing: 20) {
        ForEach([TagColor.red, .blue, .green]) { color in
            StickyCard(text: "Só luz quente, nada acima de 3000K.", color: .yellow)
                .colorTagDot(color)
                .frame(width: 100, height: 90)
        }
    }
    .padding(24)
    .background(Theme.canvas)
}

#Preview("Tamanhos escolhidos", traits: .fixedLayout(width: 520, height: 280)) {
    HStack(alignment: .top, spacing: 20) {
        StickyCard(text: "Menor: 80 × 80, com a letra um pouco menor.", color: .yellow)
            .contentScaled(for: BoardItem(kind: .sticky, title: ""), width: 80, height: 80)
            .frame(width: 80, height: 80)
        StickyCard(text: "Padrão: 120 × 120.", color: .pink)
            .frame(width: 120, height: 120)
        StickyCard(text: "Muito grande: 220 × 220, com mais espaço para o texto.", color: .green)
            .contentScaled(for: BoardItem(kind: .sticky, title: ""), width: 220, height: 220)
            .frame(width: 220, height: 220)
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif
