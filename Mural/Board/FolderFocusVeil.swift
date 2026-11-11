import MuralKit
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
    /// O véu é um dos poucos leitores da pasta em foco: ela muda sem o corpo do mural ser refeito.
    let focus: FolderFocus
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
        #if DEBUG
        let _ = focus.noteEvaluation(\.veil)
        #endif
        let isVeiled = focus.folder != nil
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
        // A entrada e a saída animam, menos sob uma página aberta ou com Reduzir Movimento. Quem estava acima do véu fica acima
        // até ele sumir de fato (`FolderFocus.leaving`): o fim da saída o solta; sem animação, o fim chega logo depois deste corpo.
        .transaction(value: isVeiled) { transaction in
            if !transaction.disablesAnimations {
                transaction.animation = isCovered || reduceMotion ? nil : .smooth(duration: 0.25)
            }
            guard !isVeiled else { return }
            let exit = focus.exits
            transaction.addAnimationCompletion(criteria: .removed) { focus.veilDidLeave(after: exit) }
        }
        .onChange(of: isVeiled, initial: true) { _, veiled in paperLight.isFocusingFolder = veiled }
    }
}

/// A camada de um cartão do mural (`BoardFocus.layer`): a de repouso, que o mural calcula, ou, com o véu na tela, acima dele para
/// a pasta em foco, a pasta de destino e o cartão arrastado. Só esses podem subir, então só eles leem a pasta em foco: os outros
/// cartões não são reavaliados quando ela muda.
struct FolderFocusLayer: ViewModifier {
    let focus: FolderFocus
    let item: BoardItem
    /// O arrasto e os filtros de agora, sem a pasta em foco (o corpo do mural não a lê).
    let resting: BoardFocus
    let emphasis: Double
    /// Parte de um grupo arrastado: fica por cima dos outros cartões, como o arrastado.
    let isGroupDragged: Bool

    func body(content: Content) -> some View {
        content.zIndex(layer)
    }

    private var layer: Double {
        guard isGroupDragged || item.kind == .folder || item.id == resting.dragged else {
            return resting.layer(for: item, emphasis: emphasis)
        }
        var current = resting
        // O véu continua na tela enquanto some: a pasta que acabou de sair de foco segue acesa até ele sumir.
        current.hoveredFolder = focus.folder ?? focus.leaving
        // O arrasto de um grupo tira o foco ao começar: o grupo fica acima do véu enquanto ele some.
        if isGroupDragged { return current.hasVeil ? BoardFocus.aboveVeilLayer + 2 : 4 }
        return current.layer(for: item, emphasis: emphasis)
    }
}
