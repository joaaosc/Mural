import SwiftUI

/// Encolhe o cartão arrastado até um tamanho mínimo, em direção ao ponteiro, enquanto ele está
/// sobre uma pasta: assim a pasta continua visível por baixo. É só escala, sem filtro: um filtro Metal (mesmo desligado)
/// faz o SwiftUI achatar o cartão numa imagem e tira dele as views do AppKit (a prévia de vídeo).
///
/// `progress` 0 é o tamanho normal e 1, o mínimo. A view fica sempre no mesmo ramo, para o cartão não ser recriado no meio
/// do arrasto.
///
/// O tamanho do cartão vem de quem chama, e não de um `visualEffect`: este modificador está em todos os cartões do mural, e um
/// `visualEffect` seria reavaliado em cada um deles a cada quadro de rolagem e de zoom, mesmo com o cartão parado.
@Animatable
struct FolderHoverShrink: ViewModifier {
    var progress: Double
    /// Ponteiro no quadro do cartão, em pontos (pode cair fora de 0...largura e 0...altura).
    @AnimatableIgnored var anchor: CGPoint
    /// Escala no fim da transição; 1 quando o cartão já é pequeno e não precisa encolher.
    @AnimatableIgnored var minScale: CGFloat
    /// O tamanho do cartão, em pontos.
    @AnimatableIgnored var size: CGSize

    /// Lado maior do cartão encolhido, em pontos.
    static let minimumLongestSide: CGFloat = 72

    /// Escala que deixa o lado maior do cartão em `minimumLongestSide`; 1 se ele já for menor.
    static func minScale(for size: CGSize) -> CGFloat {
        let longest = max(size.width, size.height)
        guard longest > minimumLongestSide else { return 1 }
        return minimumLongestSide / longest
    }

    func body(content: Content) -> some View {
        content.scaleEffect(1 - progress * (1 - minScale), anchor: Self.unit(anchor, in: size))
    }

    /// A âncora como fração do quadro do cartão.
    private static func unit(_ anchor: CGPoint, in size: CGSize) -> UnitPoint {
        UnitPoint(
            x: size.width > 0 ? anchor.x / size.width : 0.5,
            y: size.height > 0 ? anchor.y / size.height : 0.5)
    }
}

#if DEBUG
#Preview("Encolher sobre a pasta") {
    @Previewable @State var isShrunk = false

    VStack(spacing: 20) {
        RoundedRectangle(cornerRadius: Theme.mediaCorner)
            .fill(.orange.gradient)
            .frame(width: 150, height: 190)
            .modifier(
                FolderHoverShrink(
                    progress: isShrunk ? 1 : 0,
                    anchor: CGPoint(x: 75, y: 95),
                    minScale: FolderHoverShrink.minScale(for: CGSize(width: 150, height: 190)),
                    size: CGSize(width: 150, height: 190))
            )
            .animation(.smooth(duration: 0.5), value: isShrunk)

        Button(isShrunk ? "Crescer" : "Encolher") { isShrunk.toggle() }
    }
    .padding(40)
    .background(Theme.canvas)
}
#endif
