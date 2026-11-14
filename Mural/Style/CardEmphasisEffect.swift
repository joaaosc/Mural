import MuralKit
import SwiftUI

/// Leva a cor do cartão à do mural por uma cobertura opaca da cor do mural sobre o quadro dele, sem filtro: um filtro Metal
/// (mesmo desligado) faz o SwiftUI achatar o cartão numa imagem e tira dele as views do AppKit (a prévia de vídeo).
@Animatable
struct CardEmphasisEffect: ViewModifier {
    var emphasis: Double
    /// Dá à cobertura o canto do cartão; o tipo de um cartão não muda.
    @AnimatableIgnored var kind: ItemKind = .video

    /// Altura da faixa que cobre o leque da pasta: três miniaturas de 84 pt, a mais baixa 14 pt abaixo do meio e a mais alta 14 acima,
    /// com a inclinação.
    private static let fanBandHeight: CGFloat = 130

    /// Esmaecido é qualquer destaque abaixo de 1. O ambiente leva só isto, e não o destaque: o destaque anima quadro a
    /// quadro, e cada leitor seria reavaliado em todos eles; o booleano muda só ao cruzar o 1.
    static func isDimmed(_ emphasis: Double) -> Bool { emphasis < 1 }

    func body(content: Content) -> some View {
        content
            .overlay {
                EmphasisCover(shape: Theme.shape(for: kind), amount: 1 - emphasis)
            }
            // O leque da pasta passa da borda direita do quadro (o filtro antigo alcançava o que ultrapassava o quadro): uma
            // faixa com a altura do leque leva as miniaturas à cor do mural junto com a folha.
            .overlay(alignment: .trailing) {
                if kind == .folder {
                    EmphasisCover(shape: Rectangle(), amount: 1 - emphasis)
                        .frame(width: FolderCard.fanReach, height: Self.fanBandHeight)
                        .offset(x: FolderCard.fanReach)
                }
            }
            .environment(\.cardIsDimmed, Self.isDimmed(emphasis))
    }
}

/// A cobertura da cor do mural sobre o cartão esmaecido. É uma folha, e só ela lê a cor do mural, e só quando há o que cobrir:
/// o cartão sem esmaecer não depende do tema, e mudar o tema (a cada passo da roda de cor do tema próprio) não o toca.
private struct EmphasisCover<S: Shape>: View {
    let shape: S
    /// Quanto da cor do mural cobre o cartão: 0 o deixa como está.
    let amount: Double

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape
            .fill(amount > 0 ? canvas : .clear)
            .opacity(amount)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// A cor do mural já resolvida: com a cor dinâmica, o desenho a resolvia de novo em cada cartão a cada quadro (custo que
    /// aparecia na medição de passar o ponteiro pelas pastas). A paleta e a aparência, lidas aqui, trocam a cor quando mudam.
    private var canvas: Color {
        #if DEBUG
        Theme.noteEvaluation(\.emphasis)
        #endif
        return Theme.canvas(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast))
    }
}

#if DEBUG
/// Material, botão redondo do cartão e miniatura com destaque 1 ao lado dos mesmos sem efeito nenhum: precisam sair iguais.
/// Embaixo, os mesmos esmaecidos.
#Preview("Filtro desligado não muda o cartão", traits: .fixedLayout(width: 520, height: 470)) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralCardEmphasis-preview.png")
    let colors = [Color(red: 0.25, green: 0.55, blue: 0.85), Color(red: 0.85, green: 0.35, blue: 0.45)]
    if let data = PreviewImages.png(colors: colors, size: CGSize(width: 300, height: 220)) {
        try? data.write(to: url)
    }
    // O corpo do `#Preview` é sintetizado sem isolamento; a função local precisa do ator principal para criar o `MediaCard`.
    @MainActor func sample(caption: String) -> some View {
        HStack(spacing: 14) {
            MediaCard(url: url, kind: .image)
                .overlay(alignment: .bottomLeading) { CardCaptionView(caption: caption) }
                .frame(width: 130, height: 100)
            Image(systemName: "play.fill")
                .frame(width: 26, height: 26)
                .roundCardButtonBackground()
            Text("Texto livre")
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 8))
        }
    }
    return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 18) {
        GridRow {
            Text("Sem efeito")
            sample(caption: "Legenda")
        }
        GridRow {
            Text("Destaque 1")
            sample(caption: "Legenda").cardEmphasis(1, kind: .image)
        }
        GridRow {
            Text("Esmaecido")
            sample(caption: "Legenda").cardEmphasis(0.3, kind: .image)
        }
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif
