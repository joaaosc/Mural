import Foundation
import MuralKit

/// Os campos de texto de um cartão que a busca enxerga. Ficam separados para o resultado dizer ONDE a palavra apareceu
/// e para a pontuação valorizar mais a legenda do que o corpo de uma nota.
public enum SearchField: String, CaseIterable, Sendable {
    case title, text, caption
    /// A etiqueta antiga (`BoardItem.tag`, texto único).
    case label
    case tags, checklist, link, reminder, music, contact, embedded
    /// Nome e caminho do alvo de uma referência a arquivo (o caminho é o deste Mac).
    case fileReference
    /// Título, subtítulo, lugar e nome do app de um cartão de app.
    case appLink
    /// Nomes das colunas e células de texto de uma tabela.
    case table
    /// As contas de um cartão de função.
    case plot
    /// O texto extraído do PDF ou EPUB do cartão (não entra em `SearchDocument.fields`: vive em pedaços no índice).
    case documentText, imageText
}

/// Uma unidade pesquisável: o próprio mural, um cartão (pasta inclusa) ou um texto livre. É um valor simples e `Sendable`
/// para poder ser montado fora do ator principal e entregue ao índice.
public struct SearchDocument: Identifiable, Sendable, Equatable {
    public enum ID: Hashable, Sendable {
        case board(BoardID)
        case item(BoardID, UUID)
        case freeText(BoardID, UUID)
        case diagram(BoardID, UUID)

        public var boardID: BoardID {
            switch self {
            case .board(let id), .item(let id, _), .freeText(let id, _), .diagram(let id, _): id
            }
        }
    }

    public enum Kind: Equatable, Sendable {
        case board
        case card(ItemKind)
        case freeText
        case diagram
    }

    public var id: ID
    public var boardID: BoardID
    public var boardName: String
    public var kind: Kind
    public var title: String
    /// Títulos das pastas, da raiz até a pasta-mãe. Vazio na raiz e para o documento do mural.
    public var path: [String]
    public var parentID: UUID?
    public var colorTag: TagColor?
    public var tags: [String]
    public var fields: [SearchField: String]
    public var updatedAt: Date
    /// Anexos da nota (imagens coladas e cartões embutidos), para `tem:anexo`.
    public var attachmentCount: Int = 0
    /// Tarefas ainda por fazer e já feitas da lista do cartão, para `tem:tarefa` e `tarefa:aberta|feita`.
    public var openTaskCount: Int = 0
    public var doneTaskCount: Int = 0
    /// Trechos destacados do PDF, para `tem:destaque`.
    public var highlightCount: Int = 0
    var imageFileName: String?

    /// Quantos níveis de pasta o `path` sobe: o bastante para qualquer organização real, e corta dado corrompido.
    private static let maximumPathDepth = 8
    private static let freeTextTitleLength = 60

    public static func documents(for board: Board, boardID: BoardID, boardName: String, updatedAt: Date) -> [SearchDocument] {
        var result: [SearchDocument] = [
            SearchDocument(
                id: .board(boardID), boardID: boardID, boardName: boardName, kind: .board, title: boardName, path: [],
                parentID: nil, colorTag: nil, tags: [], fields: compact([.title: boardName]), updatedAt: updatedAt)
        ]
        let byID = Dictionary(board.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for item in board.items {
            var fields: [SearchField: String] = [
                .title: item.title,
                .text: item.text ?? "",
                .caption: item.caption ?? "",
                .label: item.tag ?? "",
                .tags: item.tags.joined(separator: "\n"),
            ]
            if let checklist = item.checklist {
                fields[.checklist] = joined(
                    [checklist.title, checklist.intro] + checklist.sections.flatMap { [$0.title] + $0.entries.map(\.text) })
            }
            if let link = item.link {
                fields[.link] = joined([link.url.absoluteString, link.pageTitle, link.siteName, link.summary])
            }
            if let reminder = item.reminder {
                fields[.reminder] = joined([reminder.title, reminder.notes, reminder.listTitle])
            }
            if let music = item.music {
                fields[.music] = joined([music.title, music.libraryPlaylistName])
            }
            if let contact = item.contact {
                fields[.contact] = joined(
                    [contact.displayName, contact.organization] + contact.phones.map(\.value) + contact.emails.map(\.value))
            }
            if let reference = item.fileReference {
                fields[.fileReference] = joined([reference.displayName, reference.path])
            }
            if let table = item.table {
                fields[.table] = joined(
                    table.columns.map(\.name) + [table.chart?.title]
                        + table.rows.joined().map { if case .text(let text) = $0 { text } else { nil } })
            }
            if let plot = item.plot { fields[.plot] = joined(plot.expressions) }
            if let appLink = item.appLink {
                if appLink.app == .maps {
                    // Anexo 6 §2.4: nunca indexa place.name, place.address, subtitle nem título legado sem autoria da pessoa.
                    if item.hasUnauthoredMapTitle { fields[.title] = nil }
                    fields[.appLink] = joined([appLink.app.displayName])
                } else {
                    fields[.appLink] = joined(
                        [appLink.title, appLink.subtitle, appLink.place?.name, appLink.place?.address, appLink.app.displayName])
                }
            }
            fields[.embedded] = joined(item.embeddedCards.compactMap { $0.card?.title })
            let tasks = item.checklist?.progress ?? (done: 0, total: 0)

            result.append(
                SearchDocument(
                    id: .item(boardID, item.id), boardID: boardID, boardName: boardName, kind: .card(item.kind),
                    title: item.hasUnauthoredMapTitle ? AppLinkApp.maps.displayName : item.title, path: path(of: item, in: byID),
                    parentID: item.parentID, colorTag: item.colorTag,
                    tags: item.tags, fields: compact(fields), updatedAt: updatedAt, attachmentCount: item.attachments?.count ?? 0,
                    openTaskCount: tasks.total - tasks.done, doneTaskCount: tasks.done, highlightCount: item.highlights.count,
                    imageFileName: item.kind == .image && item.fileReference == nil ? item.fileName : nil))
        }

        for freeText in board.freeTexts {
            let firstLine = freeText.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            result.append(
                SearchDocument(
                    id: .freeText(boardID, freeText.id), boardID: boardID, boardName: boardName, kind: .freeText,
                    title: String(firstLine.trimmingCharacters(in: .whitespaces).prefix(freeTextTitleLength)), path: [],
                    parentID: nil, colorTag: nil, tags: [], fields: compact([.text: freeText.text]), updatedAt: updatedAt))
        }
        for diagram in board.diagrams {
            let text = (diagram.diagram.nodes.map(\.label) + diagram.diagram.edges.compactMap(\.label)).joined(separator: "\n")
            // O título é uma linha só: o texto todo (um nó por linha) continua nos campos de busca.
            let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            result.append(
                SearchDocument(
                    id: .diagram(boardID, diagram.id), boardID: boardID, boardName: boardName, kind: .diagram,
                    title: String(firstLine.trimmingCharacters(in: .whitespaces).prefix(freeTextTitleLength)), path: [], parentID: nil,
                    colorTag: nil, tags: [],
                    fields: compact([.text: text]), updatedAt: updatedAt))
        }
        return result
    }

    /// Sobe por `parentID` até a raiz. O conjunto de visitados evita laço infinito em dado corrompido, e um pai que não existe
    /// (ou não é pasta) simplesmente encerra a subida.
    private static func path(of item: BoardItem, in byID: [UUID: BoardItem]) -> [String] {
        var titles: [String] = []
        var visited: Set<UUID> = [item.id]
        var next = item.parentID
        while let parentID = next, titles.count < maximumPathDepth, visited.insert(parentID).inserted,
            let parent = byID[parentID], parent.kind == .folder
        {
            titles.append(parent.title)
            next = parent.parentID
        }
        return titles.reversed()
    }

    /// Junta os pedaços não vazios, um por linha; `""` quando não sobra nenhum.
    private static func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Campo sem texto não entra: assim "tem legenda?" é só olhar se a chave existe.
    private static func compact(_ fields: [SearchField: String]) -> [SearchField: String] {
        fields.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

extension SearchDocument {
    /// Referência a um cartão com o que basta para localizá-lo (mural e id), para quem vai revelá-lo sem ter passado pelo índice.
    /// Fica numa extensão para o struct manter o inicializador de todos os campos.
    public init(locating itemID: UUID, kind: ItemKind, title: String, in boardID: BoardID, boardName: String) {
        self.init(
            id: .item(boardID, itemID), boardID: boardID, boardName: boardName, kind: .card(kind), title: title, path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [:], updatedAt: .distantPast)
    }
}
