import MuralKit
import SwiftUI

/// Mistura a cor de cada pixel, inclusive fora dos limites de layout, preservando seu alfa.
///
/// O cartão fica sempre no mesmo ramo, esmaecido ou não: trocar de ramo (um `if` que entra e sai do filtro) recria o
/// cartão inteiro. Era o que acontecia no último quadro da volta ao destaque, ao sair da prévia de uma pasta: todos os
/// cartões esmaecidos do mural eram recriados juntos (miniaturas recarregadas, estado perdido) e o mural engasgava. Por
/// isso o filtro é ligado e desligado por `isEnabled`, e só `usesShader` (fixo pelo tipo do cartão) decide o ramo.
@Animatable
struct CardEmphasisEffect: ViewModifier {
    var emphasis: Double
    /// Falso no vídeo: a camada nativa do player (AppKit) não desenha dentro de uma camada filtrada, e o filtro precisa
    /// ficar sempre na árvore. O vídeo esmaece por uma cobertura na cor do mural, que dá a mesma mistura num cartão opaco.
    @AnimatableIgnored var usesShader = true

    /// Só o vídeo dispensa o shader; o tipo de um cartão não muda, então o ramo também não.
    static func usesShader(for kind: ItemKind) -> Bool { kind != .video }

    /// Esmaecido é qualquer destaque abaixo de 1. O ambiente leva só isto, e não o destaque: o destaque anima quadro a
    /// quadro, e cada leitor seria reavaliado em todos eles; o booleano muda só ao cruzar o 1.
    static func isDimmed(_ emphasis: Double) -> Bool { emphasis < 1 }

    @AnimatableIgnored @Environment(\.colorScheme) private var colorScheme
    @AnimatableIgnored @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        // A cor do mural chega ao shader já resolvida: com a cor dinâmica, o desenho a resolvia de novo em cada cartão a
        // cada quadro (custo que aparecia na medição de passar o ponteiro pelas pastas). A paleta e a aparência, lidas aqui,
        // trocam a cor quando mudam.
        let canvas = Theme.canvas(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast))
        Group {
            if usesShader {
                content.colorEffect(
                    ShaderLibrary.default.muralCardEmphasis(.color(canvas), .float(Float(emphasis))),
                    isEnabled: Self.isDimmed(emphasis))
            } else {
                content.overlay {
                    RoundedRectangle(cornerRadius: Theme.mediaCorner)
                        .fill(canvas)
                        .opacity(1 - emphasis)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .environment(\.cardIsDimmed, Self.isDimmed(emphasis))
    }
}

#if DEBUG
/// Material, vidro e miniatura com o filtro desligado (destaque 1) ao lado dos mesmos sem filtro nenhum: precisam sair iguais,
/// já que o filtro fica sempre na árvore. Embaixo, os mesmos esmaecidos.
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
                .glassEffect(.regular, in: .circle)
            Text("Texto livre")
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 8))
        }
    }
    return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 18) {
        GridRow {
            Text("Sem filtro")
            sample(caption: "Legenda")
        }
        GridRow {
            Text("Destaque 1")
            sample(caption: "Legenda").cardEmphasis(1, usesShader: true)
        }
        GridRow {
            Text("Esmaecido")
            sample(caption: "Legenda").cardEmphasis(0.3, usesShader: true)
        }
        GridRow {
            Text("Cobertura, como no vídeo")
            sample(caption: "Legenda").cardEmphasis(0.3, usesShader: false)
        }
    }
    .padding(24)
    .background(Theme.canvas)
}
#endif
