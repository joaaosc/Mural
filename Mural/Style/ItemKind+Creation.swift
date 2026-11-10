import MuralKit

extension ItemKind {
    /// Nome do tipo nos botões de criar e no popup de colar.
    var creationTitle: String {
        switch self {
        case .text: "Card de texto"
        case .sticky: "Sticker"
        case .checklist: "Lista"
        case .image: "Imagem"
        case .video: "Vídeo"
        case .audio: "Áudio"
        case .pdf: "PDF"
        case .book: "Livro"
        case .folder: "Pasta"
        case .link: "Link"
        case .reminder: "Lembrete"
        case .music: "Apple Music"
        case .contact: "Contato"
        case .fileReference: "Referência a arquivo"
        case .appLink: "Cartão de app"
        }
    }

    /// Símbolo do tipo nos botões de criar e no popup de colar.
    var creationSymbol: String {
        switch self {
        case .text: "text.document"
        case .sticky: "square.text.square"
        case .checklist: "checklist"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "richtext.page"
        case .book: "richtext.page"
        case .folder: "folder"
        case .link: "link"
        case .reminder: "checklist.checked"
        case .music: "music.note"
        case .contact: "person.crop.circle"
        case .fileReference: "document"
        case .appLink: "app"
        }
    }
}
