import SwiftUI

/// O livro de capa dura, só desenho: capa na proporção 2:3, vinco discreto da lombada à esquerda com um fio de luz ao lado,
/// borda de páginas à direita e embaixo, cantos arredondados só do lado de fora e a sombra dos cartões. Sem capa (ou enquanto ela
/// carrega), uma capa de tecido na cor de destaque esmaecida, com o título em serifa e o autor embaixo.
///
/// Tudo é medido a partir de `width` (a referência é 150 × 225 pt; legível a partir de 75 × 112), a árvore é a mesma com ou sem
/// capa (a imagem entra por cima do tecido, sem trocar de ramo) e nada anima.
struct BookCoverView: View {
    let title: String
    var author: String?
    var cover: Image?
    var width: CGFloat = 150
    /// Miniaturas de lista desligam a sombra: 25 sombras de 6 pt pesariam mais que o livro.
    var showsShadow = true

    @Environment(\.colorScheme) private var colorScheme

    private var height: CGFloat { width * 1.5 }
    /// O quanto das páginas aparece à direita e embaixo.
    private var pagesEdge: CGFloat { max(1.5, width * 0.02) }
    /// O vinco da lombada: com o fio de luz ao lado, ocupa até ~6 % da largura (era 7 % só de sombra, que escurecia a capa).
    private var spineWidth: CGFloat { max(1.5, width * 0.05) }
    /// A opacidade MÁXIMA do vinco (na borda esquerda, sumindo em degradê até a capa): sombra de lombada, não véu sobre a arte.
    static func spineOpacity(isDark: Bool) -> Double { isDark ? 0.28 : 0.18 }
    /// O canto do cartão (`Theme.cardCorner`, definido para 150 pt de largura) proporcional ao livro: o anel de seleção e o de foco do
    /// cartão têm esse mesmo raio, e a miniatura de lista não fica com um canto maior que a capa.
    private var cornerRadius: CGFloat { max(2, Theme.cardCorner * width / 150) }
    private var hairline: CGFloat { width >= 100 ? 1 : 0.5 }
    /// Abaixo disto o texto do tecido não se lê: a miniatura mostra só a cor.
    private var showsText: Bool { width >= 64 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            pages
            board
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .modifier(OptionalCardShadow(isOn: showsShadow))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isImage)
    }

    private var accessibilityLabel: String {
        guard let author, !author.isEmpty else {
            return String(localized: "Livro, \(title)", comment: "Rótulo falado da capa de um livro. O valor é o título.")
        }
        return String(
            localized: "Livro, \(title), de \(author)", comment: "Rótulo falado da capa de um livro. Os valores são o título e o autor.")
    }

    // MARK: Páginas

    /// Só o lado de fora tem canto arredondado: a lombada fica reta.
    private func shape(leading: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: leading, bottomLeadingRadius: leading, bottomTrailingRadius: cornerRadius,
            topTrailingRadius: cornerRadius, style: .continuous)
    }

    /// O bloco de páginas fica por baixo da capa, deslocado para baixo e à direita: sobra uma tira clara nesses dois lados, com
    /// um fio mais escuro no meio dela (duas folhas).
    private var pages: some View {
        shape(leading: 0)
            .fill(colorScheme == .dark ? Color(red: 0.74, green: 0.72, blue: 0.66) : Color(red: 0.96, green: 0.94, blue: 0.89))
            .overlay {
                shape(leading: 0).inset(by: pagesEdge / 2).stroke(.black.opacity(0.14), lineWidth: 0.5)
            }
            .overlay { shape(leading: 0).strokeBorder(.black.opacity(0.2), lineWidth: 0.5) }
            .frame(width: width - spineWidth, height: height - pagesEdge)
            .offset(x: spineWidth, y: pagesEdge)
    }

    // MARK: Capa

    private var board: some View {
        shape(leading: 1)
            .fill(fabric)
            .frame(width: width - pagesEdge, height: height - pagesEdge)
            .overlay { artwork }
            .overlay { fabricLabel.opacity(cover == nil ? 1 : 0) }
            .overlay(alignment: .leading) { spine }
            .clipShape(shape(leading: 1))
            .overlay { shape(leading: 1).strokeBorder(.black.opacity(0.22), lineWidth: 0.5) }
    }

    /// A imagem por cima do tecido; sem ela, o tecido aparece. Cortada no centro se a proporção não for 2:3.
    @ViewBuilder
    private var artwork: some View {
        if let cover { cover.resizable().scaledToFill() }
    }

    /// Tecido: a cor de destaque misturada com cinza e escurecida, para o texto claro ler com qualquer cor de destaque.
    private var fabric: Color {
        Color.accentColor.mix(with: .gray, by: 0.3).mix(with: .black, by: colorScheme == .dark ? 0.55 : 0.42)
    }

    private var fabricLabel: some View {
        VStack(spacing: width * 0.04) {
            Text(title)
                .font(.system(size: max(13.5, width * 0.11), weight: .semibold, design: .serif))
                .lineLimit(4)
                .minimumScaleFactor(0.75)
            Rectangle().fill(.white.opacity(0.4)).frame(width: width * 0.16, height: 0.75)
            Spacer(minLength: 0)
            if let author, !author.isEmpty {
                Text(author)
                    .font(.system(size: max(12.5, width * 0.07), design: .serif))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white.opacity(0.92))
        .padding(.leading, spineWidth + width * 0.08)
        .padding(.trailing, width * 0.07)
        .padding(.vertical, width * 0.09)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(showsText ? 1 : 0)
    }

    /// A lombada: um vinco fino que some em degradê, com um fio de luz do lado de dentro (a dobradiça). Não chega a cobrir a arte.
    private var spine: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(Self.spineOpacity(isDark: colorScheme == .dark)), .black.opacity(0)],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: spineWidth)
            Rectangle().fill(.white.opacity(0.28)).frame(width: hairline)
        }
    }
}

/// Liga ou desliga a sombra dos cartões; a escolha é fixa por uso, então o ramo nunca troca com a view viva.
private struct OptionalCardShadow: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.cardShadow() } else { content }
    }
}

#if DEBUG
#Preview("Capa dura") {
    HStack(spacing: 24) {
        BookCoverView(title: "Dom Casmurro", author: "Machado de Assis")
        BookCoverView(title: "Memórias Póstumas de Brás Cubas", author: "Machado de Assis", width: 75)
        BookCoverView(title: FakeBookSearch.samples[2].title, author: nil, width: 112)
    }
    .padding(32)
    .background(Theme.canvas)
}
#endif
