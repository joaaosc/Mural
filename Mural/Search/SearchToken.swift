import Foundation
import MuralKit

/// Uma ficha da busca: um filtro comum (etiqueta, tipo de cartão ou cor) que a pessoa escolhe com um clique, sem digitar o
/// operador. Por dentro ela vira `tag:`, `tipo:` ou `cor:` somado ao texto antes de a consulta ser interpretada.
struct SearchToken: Identifiable, Hashable {
    enum Kind: String {
        case tag
        case type
        case color
        /// "Neste mural": restringe a busca a um mural (⌘F no mural). Não vira operador: o índice recebe o mural à parte.
        case scope
    }

    let kind: Kind
    /// O valor que vai depois do operador: o nome da etiqueta, o tipo (`foto`) ou a cor (`azul`).
    let value: String
    /// O que aparece na ficha e na sugestão.
    let title: String
    /// Símbolo do tipo de cartão; `nil` para etiqueta e cor.
    let symbol: String?
    /// A cor, nas fichas de cor.
    let color: TagColor?

    var id: String { "\(kind.rawValue)-\(value)" }

    /// O operador que a ficha representa. Valor com espaço vai entre aspas, senão a consulta o partiria em duas palavras.
    var operatorText: String {
        let name: String
        switch kind {
        case .tag: name = "tag"
        case .type: name = "tipo"
        case .color: name = "cor"
        case .scope: return ""
        }
        // Aspas dentro do nome fechariam o valor antes da hora: somem do operador (a busca ignora pontuação nas comparações).
        let safe = value.replacingOccurrences(of: "\"", with: "")
        return safe.contains(where: \.isWhitespace) ? "\(name):\"\(safe)\"" : "\(name):\(safe)"
    }

    static func scope(_ boardID: BoardID) -> SearchToken {
        SearchToken(
            kind: .scope, value: boardID.description,
            title: String(localized: "Neste mural", comment: "Ficha de busca que limita os resultados ao mural aberto"),
            symbol: "rectangle.on.rectangle", color: nil)
    }

    /// O mural da ficha de escopo.
    var scopeBoardID: BoardID? {
        guard kind == .scope, let id = UUID(uuidString: value) else { return nil }
        return BoardID(rawValue: id)
    }

    static func tag(_ name: String) -> SearchToken {
        SearchToken(kind: .tag, value: name, title: name, symbol: nil, color: nil)
    }
}

/// As sugestões fixas de fichas: os tipos de cartão e as cores que a consulta entende.
enum SearchTokenCatalog {
    static let types: [SearchToken] = [
        type("Fotos", "foto", .image), type("Notas", "nota", .text), type("Notas adesivas", "postit", .sticky),
        type("Listas", "lista", .checklist), type("Links", "link", .link), type("PDFs", "pdf", .pdf),
        type("Músicas", "musica", .music), type("Contatos", "contato", .contact),
        type("Lembretes", "lembrete", .reminder), type("Áudios", "audio", .audio), type("Arquivos", "arquivo", .fileReference),
        type("Apps", "app", .appLink), type("Tabelas", "tabela", .table), type("Funções", "funcao", .plot),
        type("Pastas", "pasta", .folder),
    ]

    static let colors: [SearchToken] = [
        color("Vermelho", "vermelho", .red), color("Laranja", "laranja", .orange), color("Amarelo", "amarelo", .yellow),
        color("Verde", "verde", .green), color("Azul", "azul", .blue), color("Roxo", "roxo", .purple),
        color("Cinza", "cinza", .gray),
    ]

    /// `value` é a palavra que a consulta entende (`tipo:foto`) e não muda com o idioma; só o título da ficha é traduzido.
    private static func type(_ title: LocalizedStringResource, _ value: String, _ kind: ItemKind) -> SearchToken {
        SearchToken(kind: .type, value: value, title: String(localized: title), symbol: kind.creationSymbol, color: nil)
    }

    private static func color(_ title: LocalizedStringResource, _ value: String, _ color: TagColor) -> SearchToken {
        SearchToken(kind: .color, value: value, title: String(localized: title), symbol: nil, color: color)
    }
}
