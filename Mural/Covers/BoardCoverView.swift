import MuralDiagram
import MuralKit
import SwiftUI

/// A capa de um mural: o mural inteiro, reduzido, com os próprios cartões.
///
/// O enquadramento (escala e posição de cada cartão) vem de `BoardCoverLayout`; aqui só se desenha. Os cartões são os
/// mesmos do mural (`CardView`), então a capa muda junto com eles. Fica de fora o que o `ImageRenderer` não desenha
/// (vidro e material): o texto livre ganha um branco translúcido no lugar do vidro, e a legenda do cartão não entra.
struct BoardCoverView: View {
    /// Tamanho da capa, em pontos. `BoardCoverRenderer` desenha em 2x.
    static let size = CGSize(width: 320, height: 200)
    /// A largura mínima de um traço de tinta na capa, em pontos da capa (1,5 pixel no 2x).
    static let minimumInkWidth: CGFloat = 0.75

    let layout: BoardCoverLayout
    let model: BoardModel
    /// O tema do mural (o próprio ou o padrão do app). A capa é sempre clara, então só o tom claro dele entra.
    let palette: ThemePalette

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Na janela o mural é vidro e mostra o que há atrás; a capa não tem nada atrás, então leva a cor sólida do
            // mural no tema dele, e não a da paleta que está ativa na janela.
            palette.tones(.light).canvas.color()
            ForEach(layout.items.indices, id: \.self) { index in
                let item = layout.items[index]
                let size = layout.itemSizes[index]
                let origin = layout.coverPoint(for: item.position)
                CardView(item: item, model: model)
                    // O post-it com tamanho escolhido leva a letra e a margem proporcionais, como no mural.
                    .contentScaled(for: item, width: size.width, height: size.height)
                    .frame(width: size.width, height: size.height)
                    // A escala parte do canto de cima, à esquerda, e o deslocamento leva esse canto ao lugar da capa.
                    .scaleEffect(layout.scale, anchor: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
            ForEach(layout.diagrams) { diagram in
                let origin = layout.coverPoint(for: diagram.position)
                DiagramPreview(diagram: diagram.diagram, showsText: false)
                    .frame(width: diagram.drawnSize.width, height: diagram.drawnSize.height)
                    .scaleEffect(layout.scale, anchor: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
            // Como no mural, os textos livres ficam por cima dos cartões.
            ForEach(layout.freeTexts.indices, id: \.self) { index in
                let freeText = layout.freeTexts[index]
                let origin = layout.coverPoint(for: freeText.position)
                let size = layout.freeTextSizes[index]
                CoverFreeText(text: freeText.text, size: size)
                    .scaleEffect(layout.scale, anchor: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
            // A tinta fica por cima de tudo, como no mural, na escala da capa. Reduzido a uma fração, o lápis fino sumiria:
            // nenhuma linha fica mais fina que `minimumInkWidth`.
            if !layout.strokes.isEmpty {
                let origin = layout.coverPoint(for: .zero)
                InkPictureLayer(
                    strokes: layout.strokes, scale: layout.scale, origin: CGPoint(x: origin.x, y: origin.y),
                    minimumLineWidth: Self.minimumInkWidth)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        // Capas sempre claras, como fotos: ficam guardadas em disco e não seguem a aparência de quem as vê.
        .environment(\.colorScheme, .light)
        // A capa nunca busca nada na rede: o cartão de lugar desenha o mapa do cache ou o pino.
        .environment(\.remoteContentAllowed, false)
    }
}

/// Texto livre na capa: a mesma caixa (no tamanho do mural) e o mesmo texto do mural (`BoardFreeTextView`), com um branco
/// translúcido no lugar do vidro.
struct CoverFreeText: View {
    let text: String
    /// Tamanho do texto no mural, em pontos do mural.
    let size: BoardSize

    /// Texto mostrado enquanto o cartão de texto livre ainda está vazio.
    static var placeholder: String {
        String(localized: "Texto livre", comment: "Texto de um cartão de texto livre ainda vazio, desenhado na capa do mural")
    }

    var body: some View {
        Text(text.isEmpty ? Self.placeholder : text)
            .font(.system(size: BoardFreeTextView.fontSize(for: size)))
            .multilineTextAlignment(.center)
            .lineLimit(10)
            .minimumScaleFactor(0.65)
            .frame(width: size.width, height: size.height)
            .clipped()
            .background(.white.opacity(0.55), in: .rect(cornerRadius: 24))
    }
}
