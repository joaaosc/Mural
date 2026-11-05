import MuralKit
import SwiftUI

/// A cápsula de uma etiqueta no cartão e na página. Fundo de material (legível sobre foto, vídeo e PDF, no claro e no escuro) e
/// contorno na cor da etiqueta; sem cor, o contorno é neutro. Só desenho: o texto das etiquetas vai no valor do cartão.
struct TagCapsule: View {
    let name: String
    var color: TagColor?
    /// A versão do cartão: letra menor e largura máxima, com corte no meio do nome.
    var isCompact = true

    var body: some View {
        HStack(spacing: 3) {
            if let color {
                Circle()
                    .fill(color.color)
                    .frame(width: isCompact ? 6 : 8, height: isCompact ? 6 : 8)
            }
            Text(name)
                .font(isCompact ? .caption2.weight(.medium) : .callout)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, isCompact ? 6 : 10)
        .padding(.vertical, isCompact ? 2 : 4)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(color?.color ?? Color.secondary.opacity(0.4), lineWidth: 1) }
        .frame(maxWidth: isCompact ? 90 : nil)
        .contentShape(.capsule)
    }
}

/// A fileira de etiquetas no canto de baixo à esquerda do cartão do mural: até três cápsulas e "+N" para as demais. Sem
/// etiqueta não desenha nada (nem espaço). Fica no `CardButton`, e não em cada tipo de cartão, para valer para todos eles.
struct CardTagsRow: View {
    static let visibleCount = 3

    let tags: [String]
    @Environment(\.tagColors) private var tagColors

    var body: some View {
        if !tags.isEmpty {
            HStack(spacing: 3) {
                ForEach(tags.prefix(Self.visibleCount), id: \.self) { name in
                    TagCapsule(name: name, color: tagColors.color(for: name))
                }
                if tags.count > Self.visibleCount {
                    Text("+\(tags.count - Self.visibleCount)")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: .capsule)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            // Só desenho: o texto vai no elemento `CardTagsAccessibility`, montado fora do botão do cartão.
            .accessibilityHidden(true)
        }
    }
}

/// O elemento de acessibilidade das etiquetas do cartão: texto no RÓTULO (o valor de um elemento que não é controle não chega
/// ao XCUITest) e o id `card-tags`. Fica FORA do botão do cartão, que engole o id e o rótulo dos filhos; por isso é um
/// elemento à parte, sem desenho e sem receber cliques, e a fileira visual fica escondida.
struct CardTagsAccessibility: View {
    let tags: [String]

    var body: some View {
        // Do tamanho da fileira, e não do cartão: um elemento por cima do centro do cartão o tornaria "não clicável" para o teste.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: 22)
            .padding(.bottom, 5)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CardAccessibilityValue.tagsText(tags))
            .accessibilityIdentifier("card-tags")
    }
}
