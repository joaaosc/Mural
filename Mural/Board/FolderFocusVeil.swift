import SwiftUI

/// O esmaecimento do mural enquanto uma pasta está em foco: UMA camada da cor do mural por cima dos cartões e dos textos livres e
/// por baixo da pasta, da pasta de destino e do cartão arrastado (`BoardFocus.veilLayer`). Dá o mesmo pixel do filtro de esmaecer
/// de cada cartão (`muralCardEmphasis`: a cor vai à do mural na proporção `1 − destaque`, sem mexer na opacidade), mas o custo não
/// cresce com o total de cartões: antes cada cartão ligava um filtro Metal (uma textura por cartão) a cada entrada e saída do
/// ponteiro numa pasta.
///
/// A mistura `sourceAtop` põe a cor só onde já há algo desenhado, na proporção da opacidade de cada pixel, como o filtro fazia: o
/// fundo do mural, que deixa passar o material da janela, não ganha uma tarja da cor do mural, e a sombra dos cartões esmaece junto
/// com eles.
///
/// O retângulo só existe na árvore enquanto há pasta em foco; não recebe cliques e não existe para a acessibilidade.
struct FolderFocusVeil: View {
    let isVeiled: Bool
    /// Uma página aberta cobre o mural: o véu sai sem animar por baixo dela.
    let isCovered: Bool
    /// A luz de fundo do papel pausa enquanto o véu cobre o mural.
    let paperLight: PaperLightActivity

    /// O destaque dos cartões de fora da pasta em foco, o mesmo do filtro de antes.
    static let emphasis = 0.3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // A cor do mural já resolvida para a aparência, como no filtro de cada cartão.
        let canvas = Theme.canvas(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast))
        // O contêiner é um `ZStack` (e não um `Group`): a mistura vale para o grupo, e a transição de opacidade do retângulo
        // acontece dentro dele.
        ZStack {
            if isVeiled {
                Rectangle()
                    .fill(canvas)
                    .opacity(1 - Self.emphasis)
                    .transition(.opacity)
            }
        }
        .blendMode(.sourceAtop)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(isCovered || reduceMotion ? nil : .smooth(duration: 0.25), value: isVeiled)
        .onChange(of: isVeiled, initial: true) { _, veiled in paperLight.isFocusingFolder = veiled }
    }
}
