import Foundation
import MuralKit
import SwiftUI

/// A prévia que aparece ao passar o ponteiro sobre a pasta da demonstração: os cartões de dentro, em miniatura, desenhados pelo
/// mesmo `CardView` do mural. No app, a prévia (`FolderPeek`) vem da sessão do mural; aqui basta o que há dentro da pasta.
struct WelcomeFolderPeek: View {
    let children: [BoardItem]
    let model: BoardModel

    /// Quantos cartões cabem lado a lado na prévia.
    static let capacity = 3
    private static let scale: CGFloat = 0.55

    /// Largura da prévia, para quem a posiciona não deixar que ela saia da demonstração.
    static func width(of children: [BoardItem]) -> CGFloat {
        let shown = children.suffix(capacity)
        let tiles = shown.reduce(CGFloat(0)) { $0 + CGFloat(BoardLayout.size(of: $1).width) * scale }
        let gaps = CGFloat(max(shown.count - 1, 0)) * spacing
        return max(tiles + gaps, 90) + 2 * padding
    }

    /// Altura estimada da prévia (título + espaçamento + cartão mais alto em escala + preenchimento),
    /// para posicioná-la sempre acima da barra flutuante inferior.
    static func height(of children: [BoardItem]) -> CGFloat {
        let shown = children.suffix(capacity)
        let tallest = shown.map { CGFloat(BoardLayout.size(of: $0).height) * scale }.max() ?? 0
        let headerHeight: CGFloat = 16
        let contentSpacing: CGFloat = shown.isEmpty ? 0 : 6
        return headerHeight + contentSpacing + tallest + 2 * padding
    }

    private static let spacing: CGFloat = 8
    private static let padding: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(children.isEmpty ? String(localized: "Pasta vazia") : String(localized: "Dentro da pasta"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(children.suffix(Self.capacity)) { child in
                    let size = BoardLayout.size(of: child)
                    CardView(item: child, model: model)
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(Self.scale, anchor: .topLeading)
                        .frame(width: size.width * Self.scale, height: size.height * Self.scale, alignment: .topLeading)
                }
            }
        }
        .padding(Self.padding)
        // Fundo sólido, sem vidro nem material: a prévia é conteúdo da demonstração, como os cartões.
        .background(.background, in: .rect(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        // Enfeite que repete o que o cartão da pasta já diz.
        .accessibilityHidden(true)
    }
}
