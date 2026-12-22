import MuralKit
import SwiftUI

/// A letra cresce menos que o papel para a nota ampliada mostrar mais texto.
struct StickyCard: View {
    let text: String
    let color: StickyColor?
    var tags: [String] = []
    var caption: String?

    @Environment(\.boardCardSize) private var cardSize

    @Environment(\.boardContentScale) private var contentScale

    static func fontSize(scale: CGFloat) -> CGFloat {
        min(16, max(CardType.captionSize, CardType.bodySize * scale.squareRoot()))
    }

    var body: some View {
        let size = Self.fontSize(scale: contentScale)
        let inset = min(12, 8 * contentScale)
        let width = cardSize?.width ?? 120
        let height = cardSize?.height ?? 120
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(.system(size: size, weight: .medium, design: .rounded))
                .minimumScaleFactor(CardType.captionSize / size)
                .foregroundStyle(Theme.stickyInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(inset)
            CardTagsRow(visibleCount: width < 90 ? 0 : (width < 150 ? 1 : 3), tags: tags)
            // Em papéis baixos, a legenda continua disponível na dica e na leitura de tela.
            if height >= 90 || tags.isEmpty {
                CardCaptionView(caption: caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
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
        StickyCard(text: "Pequeno: 120 × 120.", color: .pink)
            .frame(width: 120, height: 120)
        StickyCard(text: "Personalizado: 220 × 220, com mais espaço para o texto.", color: .green)
            .contentScaled(for: BoardItem(kind: .sticky, title: ""), width: 220, height: 220)
            .frame(width: 220, height: 220)
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif
