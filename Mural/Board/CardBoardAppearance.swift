import MuralKit
import SwiftUI

/// A cadeia de modificadores visuais de cada cartão no mural (esmaecer, encolher sobre a pasta, guardar numa pasta e posição),
/// num lugar só: o canvas e o teste de que a view do AppKit do vídeo continua na janela (`VideoCardAppKitTests`) usam esta mesma
/// cadeia. Nenhum desses modificadores pode ser um filtro Metal (nem desligado): ele faz o SwiftUI achatar o cartão numa imagem e
/// a prévia de vídeo, que é uma view do AppKit, sai da janela.
struct CardBoardAppearance: ViewModifier {
    let kind: ItemKind
    let emphasis: Double
    /// Com uma página aberta (`open`), o canvas fica coberto por ela: a mudança de destaque não anima por baixo.
    let animatesEmphasis: Bool
    let isShrunk: Bool
    let shrinkAnchor: CGPoint
    let shrinkMinScale: CGFloat
    let size: CGSize
    let reduceMotion: Bool
    let offset: CGSize

    func body(content: Content) -> some View {
        content
            .cardEmphasis(emphasis, kind: kind)
            .transaction(value: emphasis) { transaction in
                if !animatesEmphasis { transaction.animation = nil }
            }
            // Sobre uma pasta: encolhe em direção ao ponteiro para a pasta continuar visível.
            .modifier(FolderHoverShrink(progress: isShrunk ? 1 : 0, anchor: shrinkAnchor, minScale: shrinkMinScale, size: size))
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.35), value: isShrunk)
            .offset(offset)
    }
}
