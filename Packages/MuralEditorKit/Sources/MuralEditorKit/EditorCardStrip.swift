import MuralKit
import SwiftUI

/// A tira padrão de um cartão embutido, para quando o app não traz a dele (`EditorServices.cardStrip`): a mesma medida da tira do
/// Mural (`EmbeddedTextAttachment.maximumWidth` × `cardHeight`), com o que dá para desenhar sem arquivo nem rede: a cor da capa da
/// música, a inicial do site, as iniciais do contato e a bolinha do lembrete.
struct EditorCardStrip: View {
    let card: EmbeddedCard
    let title: String

    private static let tileSide: CGFloat = 44
    private static let tileCorner: CGFloat = 6
    private static let corner: CGFloat = tileCorner + 8

    var body: some View {
        HStack(spacing: 10) {
            tile
                .frame(width: Self.tileSide, height: Self.tileSide)
                .clipShape(.rect(cornerRadius: Self.tileCorner))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? card.title : title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                if let detail = EditorCardWording.detail(for: card) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: EditorSymbols.symbol(of: card.itemKind))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: EmbeddedTextAttachment.maximumWidth)
        .frame(height: EmbeddedTextAttachment.cardHeight)
        .background(.fill.quaternary, in: .rect(cornerRadius: Self.corner))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var tile: some View {
        switch card {
        case .music(let music):
            EditorMusicTile(music: music)
        case .reminder(let reminder):
            let color = EditorColor.color(hex: reminder.listColorHex) ?? .accentColor
            Circle()
                .strokeBorder(color, lineWidth: 1.5)
                .background(Circle().fill(reminder.isCompleted ? color : .clear))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
        case .link(let link):
            let host = link.url.host() ?? link.url.absoluteString
            Color(hue: LinkMonogram.hue(for: host), saturation: 0.35, brightness: 0.82)
                .overlay {
                    Text(LinkMonogram.letter(for: host))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
        case .contact(let contact):
            Circle()
                .fill(.secondary.opacity(0.35))
                .overlay {
                    Text(contact.initials)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
        }
    }
}

/// A medida da tira de um cartão embutido no texto: a mesma da tira da página de leitura do Buvard (`EmbeddedCardStrip`, conferida
/// num teste do app), para o anexo reservar o espaço certo qualquer que seja a tira desenhada.
public nonisolated enum EditorCardSize {
    /// Largura máxima, em pontos.
    public static let maximumWidth: CGFloat = 320
    /// Altura, em pontos.
    public static let height: CGFloat = 60
}

/// Os textos do cartão embutido que o pacote sabe dizer sozinho. Funções puras, para conferir sem desenhar.
nonisolated enum EditorCardWording {
    /// O nome do tipo, como a leitura de tela o diz.
    static func kindName(of card: EmbeddedCard) -> String {
        switch card {
        case .music:
            String(localized: "Música", bundle: #bundle, comment: "Tipo de cartão embutido no texto, dito pela leitura de tela: música.")
        case .reminder:
            String(
                localized: "Lembrete", bundle: #bundle, comment: "Tipo de cartão embutido no texto, dito pela leitura de tela: lembrete.")
        case .link:
            String(localized: "Link", bundle: #bundle, comment: "Tipo de cartão embutido no texto, dito pela leitura de tela: link da web.")
        case .contact:
            String(localized: "Contato", bundle: #bundle, comment: "Tipo de cartão embutido no texto, dito pela leitura de tela: contato.")
        }
    }

    /// "<tipo>, <título>": "Música, Abbey Road".
    static func label(for card: EmbeddedCard, title: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return kindName(of: card) }
        return String(
            localized: "\(kindName(of: card)), \(name)", bundle: #bundle,
            comment:
                "Leitura de tela de um cartão embutido no texto. Os valores são o tipo (Música, Lembrete, Link ou Contato) e o título. Ex.: Música, Abbey Road."
        )
    }

    /// A segunda linha da tira: o artista, a lista do lembrete, o site, a organização ou o contato da pessoa. `nil` sem o que dizer.
    static func detail(for card: EmbeddedCard) -> String? {
        switch card {
        case .music(let music):
            return music.subtitle.flatMap { $0.isEmpty ? nil : $0 }
        case .reminder(let reminder):
            return reminder.listTitle.isEmpty ? nil : reminder.listTitle
        case .link(let link):
            return link.siteName.flatMap { $0.isEmpty ? nil : $0 } ?? link.url.host()
        case .contact(let contact):
            let organization = contact.organization.flatMap { $0.isEmpty || $0 == contact.displayName ? nil : $0 }
            return organization ?? contact.primaryPhone ?? contact.primaryEmail
        }
    }
}

/// Os SF Symbols do editor. Os dos tipos de cartão são os mesmos do botão de criar do Buvard (`ItemKind.creationSymbol`, conferido
/// num teste do app).
nonisolated enum EditorSymbols {
    static func symbol(of kind: ItemKind) -> String {
        switch kind {
        case .text: "text.document"
        case .sticky: "square.text.square"
        case .checklist: "checklist"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf, .book: "richtext.page"
        case .folder: "folder"
        case .link: "link"
        case .reminder: "checklist.checked"
        case .music: "music.note"
        case .contact: "person.crop.circle"
        case .fileReference: "document"
        case .appLink: "app"
        }
    }

    static func symbol(of kind: MusicItemKind) -> String {
        switch kind {
        case .album: "square.stack"
        case .song: "music.note"
        case .playlist: "music.note.list"
        case .station: "dot.radiowaves.left.and.right"
        }
    }
}

/// Cores do catálogo e das listas, que chegam como `#rrggbb`.
nonisolated enum EditorColor {
    static func color(hex: String?) -> Color? {
        guard var text = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return Color(
            .sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

#if DEBUG
#Preview("Tiras padrão", traits: .sizeThatFitsLayout) {
    VStack(alignment: .leading, spacing: 8) {
        EditorCardStrip(card: .music(MusicSnapshot(kind: .album, title: "Abbey Road", subtitle: "The Beatles")), title: "Abbey Road")
        EditorCardStrip(card: .contact(ContactSnapshot(givenName: "Fulana", familyName: "de Tal")), title: "Fulana de Tal")
        EditorCardStrip(card: .link(LinkInfo(url: URL(string: "https://www.apple.com")!)), title: "Apple")
    }
    .padding()
}
#endif
