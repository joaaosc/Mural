import Foundation
import MuralKit

/// Um trecho do campo onde a consulta apareceu. `matches` está nas coordenadas de `text`, o texto que a tela mostra.
public struct SearchSnippet: Equatable, Sendable {
    public var text: String
    public var matches: [Range<String.Index>]
}

public struct SearchHit: Identifiable, Equatable, Sendable {
    public var id: SearchDocument.ID { document.id }
    public var document: SearchDocument
    public var score: Int
    /// O campo (que não seja o título) onde a consulta apareceu; `nil` quando só o título casou ou a consulta é só de filtros.
    public var field: SearchField?
    public var snippet: SearchSnippet?
    /// Realces dentro de `document.title`.
    public var titleMatches: [Range<String.Index>]
    /// Quando o achado foi no texto de um PDF ou EPUB: a página ou o capítulo.
    public var location: SearchLocation?
}

public struct SearchResultGroup: Identifiable, Equatable, Sendable {
    public var id: BoardID { boardID }
    public var boardID: BoardID
    public var boardName: String
    public var hits: [SearchHit]
}

public struct SearchResults: Equatable, Sendable {
    public var groups: [SearchResultGroup]
    /// Quantos documentos passaram na consulta, antes do corte por `limit`.
    public var totalHits: Int
    public var isTruncated: Bool

    public static let empty = SearchResults(groups: [], totalHits: 0, isTruncated: false)
}

public struct TagSummary: Identifiable, Equatable, Sendable {
    public var id: String { TagName.key(name) }
    public var name: String
    public var count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}
