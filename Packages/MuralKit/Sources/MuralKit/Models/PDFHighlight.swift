import Foundation

/// Um trecho de texto marcado numa página de um cartão de PDF (`BoardItem.highlights`).
///
/// O trecho é guardado como posição no texto da página (`start` e `length`, em caracteres), e não como retângulos: assim a marcação
/// acompanha o texto e vale em qualquer tamanho de janela. `text` repete o trecho marcado, cortado em `maximumTextLength`
/// caracteres, para a lista de destaques e para conferir ao reabrir (se o texto da página não bate mais com ele, o arquivo mudou).
public struct PDFHighlight: Codable, Hashable, Sendable, Identifiable {
    /// Destaques por cartão: mais do que isso deixa de ser leitura e vira ruído, e mantém o registro do iCloud longe do teto de 1 MB.
    public static let maximumCount = 500
    /// Caracteres do trecho copiado em `text`.
    public static let maximumTextLength = 120

    public var id: UUID
    /// Índice da página, a partir de 0.
    public var page: Int
    /// Primeiro caractere marcado, contado no texto da página.
    public var start: Int
    /// Quantos caracteres estão marcados; sempre maior que 0 depois de `normalize(_:)`.
    public var length: Int
    public var color: StickyColor
    public var createdAt: Date
    /// O trecho marcado, cortado em `maximumTextLength` caracteres.
    public var text: String

    public init(
        id: UUID = UUID(), page: Int, start: Int, length: Int, color: StickyColor = .yellow, createdAt: Date = .now, text: String
    ) {
        self.id = id
        self.page = page
        self.start = start
        self.length = length
        self.color = color
        self.createdAt = createdAt
        self.text = text
    }

    // MARK: Normalização

    /// Os destaques como o cartão os guarda: sem página, início ou tamanho negativos, sem `length == 0` e sem página (índice + 1) ou
    /// intervalo que estoura o inteiro; só o primeiro de cada `id`; o trecho cortado em `maximumTextLength`; em ordem de página e
    /// início (em empate, pela criação e pelo `id`, para todo Mac chegar à mesma ordem) e no máximo `maximumCount`, os que ficam no
    /// começo do documento. Aplicar de novo não muda nada.
    public static func normalize(_ highlights: [PDFHighlight]) -> [PDFHighlight] {
        var seen = Set<UUID>()
        var valid: [PDFHighlight] = []
        for var highlight in highlights {
            guard highlight.page >= 0, highlight.page < .max, highlight.start >= 0, highlight.length > 0,
                !highlight.start.addingReportingOverflow(highlight.length).overflow,
                seen.insert(highlight.id).inserted
            else { continue }
            highlight.text = String(highlight.text.prefix(maximumTextLength))
            valid.append(highlight)
        }
        valid.sort(by: isOrderedBefore)
        return Array(valid.prefix(maximumCount))
    }

    private static func isOrderedBefore(_ lhs: PDFHighlight, _ rhs: PDFHighlight) -> Bool {
        if lhs.page != rhs.page { return lhs.page < rhs.page }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    // MARK: Junção

    /// Junta os destaques de dois Macs que mexeram no mesmo cartão a partir da mesma `base`, destaque a destaque pelo `id`, como a
    /// lista de tarefas (`ChecklistMerge`): ninguém perde o que marcou, e a junção nunca vira conflito nem cópia do cartão.
    ///
    /// - Parte do `remote`: o que o `local` apagou (estava na base e não está mais no local) sai, e o que o `local` criou (não estava
    ///   na base) entra.
    /// - Apagado de um lado continua apagado, mesmo que o outro lado tenha mudado a cor dele.
    /// - Nos dois lados, vale a versão do `local` se ele a mudou (cor mudada dos dois lados fica a do `local`), senão a do `remote`.
    /// - O resultado passa por `normalize(_:)`.
    public static func merge(base: [PDFHighlight], local: [PDFHighlight], remote: [PDFHighlight]) -> [PDFHighlight] {
        let baseByID = firstByID(base)
        let localByID = firstByID(local)
        var seen = Set<UUID>()
        var merged: [PDFHighlight] = []
        for theirs in remote where seen.insert(theirs.id).inserted {
            if let mine = localByID[theirs.id] {
                merged.append(mine == baseByID[theirs.id] ? theirs : mine)
            } else if baseByID[theirs.id] == nil {
                merged.append(theirs)
            }
        }
        for mine in local where baseByID[mine.id] == nil && seen.insert(mine.id).inserted {
            merged.append(mine)
        }
        return normalize(merged)
    }

    private static func firstByID(_ highlights: [PDFHighlight]) -> [UUID: PDFHighlight] {
        Dictionary(highlights.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// A lista de destaques de um cartão lida elemento a elemento: um destaque ilegível (cor ou campo que esta build não conhece, tipo
/// errado) some, e o cartão e os outros destaques ficam. Só o que não é uma lista derruba a leitura.
public struct PDFHighlightList: Decodable, Sendable {
    public let highlights: [PDFHighlight]

    /// Um elemento que nunca lança: o contêiner avança mesmo quando o destaque não pôde ser lido.
    private struct Element: Decodable {
        let highlight: PDFHighlight?

        init(from decoder: any Decoder) throws {
            highlight = try? PDFHighlight(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        highlights = try decoder.singleValueContainer().decode([Element].self).compactMap(\.highlight)
    }
}
