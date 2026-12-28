import Foundation

/// O resumo do conteúdo de um mural: quantos cartões de cada tipo e o que há em cada pasta.
///
/// Função pura sobre o `Board`, sem interface: a janela de informações do mural a mostra e outras telas podem reaproveitá-la.
/// Conta os cartões em qualquer nível (soltos no mural e dentro de pastas). Os textos livres do mural não são cartões e vêm à parte.
public struct BoardSummary: Equatable, Sendable {
    /// Uma pasta do mural, em qualquer nível.
    public struct Folder: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let color: TagColor?
        /// Cartões guardados diretamente nela (outras pastas contam como um cartão cada).
        public let itemCount: Int
    }

    /// Cartões por tipo, só dos tipos presentes. Inclui as pastas (`.folder`).
    public let counts: [ItemKind: Int]
    /// As pastas, na ordem do mural.
    public let folders: [Folder]
    /// Textos livres soltos no mural.
    public let freeTextCount: Int
    /// Diagramas soltos no mural.
    public var diagramCount = 0

    /// Os tipos presentes, na ordem em que a janela os lista.
    public var presentKinds: [ItemKind] { Self.displayOrder.filter { counts[$0, default: 0] > 0 } }

    /// Todos os cartões, pastas inclusive.
    public var total: Int { counts.values.reduce(0, +) }

    /// Os cartões que não são pastas, em qualquer nível.
    public var contentCount: Int { total - folderCount }

    public var folderCount: Int { counts[.folder, default: 0] }

    public func count(of kind: ItemKind) -> Int { counts[kind, default: 0] }

    /// Ordem de listagem dos tipos: mídia, texto, o resto e, por último, as pastas.
    public static let displayOrder: [ItemKind] = [
        .image, .video, .audio, .pdf, .book, .text, .sticky, .link, .music, .checklist, .reminder, .contact, .appLink, .table, .plot,
        .fileReference, .folder,
    ]

    public static func make(from board: Board) -> BoardSummary {
        var counts: [ItemKind: Int] = [:]
        var children: [UUID: Int] = [:]
        for item in board.items {
            counts[item.kind, default: 0] += 1
            if let parent = item.parentID { children[parent, default: 0] += 1 }
        }
        let folders = board.items.filter { $0.kind == .folder }.map {
            Folder(id: $0.id, name: $0.title, color: $0.colorTag, itemCount: children[$0.id, default: 0])
        }
        return BoardSummary(counts: counts, folders: folders, freeTextCount: board.freeTexts.count, diagramCount: board.diagrams.count)
    }
}
