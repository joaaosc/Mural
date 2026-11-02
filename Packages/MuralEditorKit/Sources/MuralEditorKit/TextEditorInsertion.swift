import MuralKit

/// O que o botão Inserir do editor oferece: as imagens, cada tipo de cartão que uma nota pode embutir e a busca no Finder. Vale para a
/// barra e para o menu Editar, na mesma ordem.
public enum TextEditorInsertion: String, CaseIterable, Identifiable, Sendable {
    case photos
    case music
    case reminder
    case link
    case contact
    case finder

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .photos: "Fotos…"
        case .music: "Música…"
        case .reminder: "Lembrete…"
        case .link: "Link…"
        case .contact: "Contato…"
        case .finder: "Procurar no Finder…"
        }
    }

    /// O símbolo do item, o mesmo do botão de criar cartão desse tipo no Mural.
    public var symbolName: String {
        switch self {
        case .photos: EditorSymbols.symbol(of: .image)
        case .music: EditorSymbols.symbol(of: .music)
        case .reminder: EditorSymbols.symbol(of: .reminder)
        case .link: EditorSymbols.symbol(of: .link)
        case .contact: EditorSymbols.symbol(of: .contact)
        case .finder: "finder"
        }
    }

    /// O tipo de cartão que o item insere; `nil` para o Finder, que insere o que os arquivos forem.
    public var itemKind: ItemKind? {
        switch self {
        case .photos: .image
        case .music: .music
        case .reminder: .reminder
        case .link: .link
        case .contact: .contact
        case .finder: nil
        }
    }

    /// Abre uma folha do próprio editor; os outros usam um painel do sistema.
    var usesSheet: Bool {
        switch self {
        case .music, .reminder, .link: true
        case .photos, .contact, .finder: false
        }
    }

    /// Os itens que o app oferece: sem catálogo de música não há "Música…", e sem a folha de lembretes não há "Lembrete…".
    public static func available(in services: any EditorServices) -> [TextEditorInsertion] {
        allCases.filter { insertion in
            switch insertion {
            case .music: services.musicCatalog != nil
            case .reminder: services.offersReminders
            case .photos, .link, .contact, .finder: true
            }
        }
    }
}
