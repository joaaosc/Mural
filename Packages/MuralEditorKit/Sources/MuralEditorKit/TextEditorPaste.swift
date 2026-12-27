import MuralKit

/// O que o editor leu da área de transferência ao colar.
enum TextEditorPaste: Sendable {
    case contacts([ContactDraft])
    case music([MusicDraft])
    case links([LinkDraft])
    /// Imagens (e o texto que veio entre elas), na ordem original.
    case images([NoteImagePaste.Piece])
    /// Células do Excel ou do Numbers, já em Markdown: um bloco, que começa e termina na própria linha.
    case table(String)
    case text(String)
    case nothing

    /// Os cartões embutidos que o colar vira: um por contato, música ou link; vazio para imagens e texto.
    ///
    /// O contato embutido não leva a foto (ela é local e o cartão embutido não tem arquivo), e a música não leva a capa. O link
    /// embutido começa com a prévia por buscar (`LinkPreviewState.pending`).
    var embeddedCards: [EmbeddedCard] {
        switch self {
        case .contacts(let drafts):
            drafts.map { .contact($0.snapshot) }
        case .music(let drafts):
            drafts.map { .music(SharedFieldPolicy.strippingLegacyCatalogMetadata(from: $0.snapshot)) }
        case .links(let drafts):
            drafts.compactMap { draft in
                guard WebLink.isCredentialFreeWebAddress(draft.url) else { return nil }
                let imageURL = draft.imageURL.flatMap { WebLink.isCredentialFreeWebAddress($0) ? $0 : nil }
                return .link(LinkInfo(url: draft.url, pageTitle: draft.title, summary: draft.summary, remoteImageURL: imageURL))
            }
        case .images, .table, .text, .nothing:
            []
        }
    }
}
