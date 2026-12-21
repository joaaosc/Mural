import Foundation
import StretchText

/// A nota como a página de leitura a enxerga, pronta para o sumário e para a busca.
///
/// Os blocos saem do texto com TODOS os parágrafos dobrados abertos: a busca procura também no que está escondido atrás da
/// frase curta, e as posições dos achados (`ReadingMatch`) contam caracteres desse texto aberto. Quem desenha a página abre os
/// parágrafos atingidos (`SearchOutcome.stretchesToOpen`) enquanto a busca vale, para o realce cair no lugar certo.
///
/// Só valores simples e `Sendable`: dá para montar fora do ator principal.
public struct NoteReadingIndex: Sendable, Equatable {
    /// Um título da nota, já achatado e com o nível relativo (0 é a raiz): o sumário do painel de leitura.
    public struct Heading: Sendable, Equatable, Identifiable {
        /// Posição na lista de títulos (também o número do id de acessibilidade da linha).
        public let id: Int
        public let title: String
        /// Profundidade no sumário, não o número de `#`: uma nota que só usa `##` e `###` começa em 0.
        public let level: Int
        /// O `ReadingBlock.id` do título, que é a âncora de rolagem da página.
        public let block: Int
        /// O título seguinte está um nível abaixo: a linha pode ser recolhida.
        public let hasChildren: Bool
    }

    /// Um achado da busca, já com o trecho em volta e a seção em que está.
    public struct Hit: Sendable, Equatable, Identifiable {
        /// Posição na lista de achados.
        public let id: Int
        public let match: ReadingMatch
        /// O título da seção que contém o achado; `nil` antes do primeiro título.
        public let sectionTitle: String?
        public let snippet: String
    }

    public struct SearchOutcome: Sendable, Equatable {
        public let hits: [Hit]
        /// A busca parou no teto de achados: há mais do que a lista mostra.
        public let isCapped: Bool
        /// Os trechos dobrados que guardam achados (com os aninhados neles): abertos, o realce cai no texto certo.
        public let stretchesToOpen: Set<StretchID>

        static let empty = SearchOutcome(hits: [], isCapped: false, stretchesToOpen: [])
    }

    /// Teto de achados de uma busca.
    public static let maximumHits = 500
    public static let maximumTitleLength = 200
    public static var untitled: String {
        String(localized: "Sem título", bundle: #bundle, comment: "Nome mostrado no sumário de uma nota para um título vazio.")
    }

    /// Os blocos da nota com todos os trechos abertos.
    public let blocks: [ReadingBlock]
    public let headings: [Heading]

    private let nestedIDs: [StretchID]
    /// O trecho (de primeiro nível) de cada bloco que foi dobrado.
    private let stretchByBlock: [Int: StretchID]

    public init(result: FoldResult) {
        let ids = result.document.stretchIDs
        nestedIDs = ids.filter { $0.depth > 1 }
        let blocks: [ReadingBlock]
        if ids.isEmpty || !nestedIDs.isEmpty {
            var state = StretchState(document: result.document)
            for id in ids { state.toggle(id) }
            blocks = ReadingBlock.blocks(for: result, state: state)
        } else {
            // A forma longa é o parágrafo original. Abrir cada dobra por ID varreria o documento a cada consulta.
            let full = NoteFolding.unfolded(result.segmentation)
            blocks = ReadingBlock.blocks(for: full, state: StretchState(document: full.document)).map { block in
                guard result.decisions.indices.contains(block.id),
                    case .folded(_, let id, _) = result.decisions[block.id]
                else { return block }
                return ReadingBlock(id: block.id, kind: block.kind, text: block.text, stretch: id, isOpen: true)
            }
        }
        self.blocks = blocks
        self.stretchByBlock = Dictionary(
            blocks.compactMap { block in block.stretch.map { (block.id, $0) } }, uniquingKeysWith: { first, _ in first })
        self.headings = Self.headings(in: blocks)
    }

    /// O trecho dobrado do bloco, se ele foi dobrado.
    public func stretch(ofBlock block: Int) -> StretchID? {
        stretchByBlock[block]
    }

    // MARK: Sumário

    /// O título em que se lê quando o primeiro bloco à vista é `block`: o último título que não passa dele. `nil` antes do
    /// primeiro título.
    public func headingID(containing block: Int) -> Int? {
        // Os blocos dos títulos crescem com a linha: busca binária pela última linha que começa até `block`.
        var low = 0
        var high = headings.count
        while low < high {
            let middle = (low + high) / 2
            if headings[middle].block <= block { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? headings[low - 1].id : nil
    }

    /// As linhas à vista, com os filhos das linhas recolhidas (`collapsed`, por id) escondidos.
    public func visibleHeadings(collapsed: Set<Int>) -> [Heading] {
        var shown: [Heading] = []
        // Nível da linha recolhida cujos filhos estão sendo pulados.
        var hiding: Int?
        for heading in headings {
            if let level = hiding {
                if heading.level > level { continue }
                hiding = nil
            }
            shown.append(heading)
            if heading.hasChildren, collapsed.contains(heading.id) { hiding = heading.level }
        }
        return shown
    }

    /// Os ids das linhas que contêm a de `id`, do pai direto até a raiz: abrir o caminho até a linha atual.
    public func ancestorIDs(of id: Int) -> [Int] {
        guard headings.indices.contains(id) else { return [] }
        var level = headings[id].level
        var ancestors: [Int] = []
        var position = id - 1
        while position >= 0, level > 0 {
            if headings[position].level < level {
                ancestors.append(headings[position].id)
                level = headings[position].level
            }
            position -= 1
        }
        return ancestors
    }

    private static func headings(in blocks: [ReadingBlock]) -> [Heading] {
        var entries: [(title: String, level: Int, block: Int)] = []
        // Os níveis de `#` dos títulos ainda abertos: o nível relativo é a profundidade da pilha.
        var open: [Int] = []
        for block in blocks {
            guard case .heading(let markdownLevel) = block.kind else { continue }
            while let last = open.last, last >= markdownLevel { open.removeLast() }
            entries.append((title(of: block), open.count, block.id))
            open.append(markdownLevel)
        }
        return entries.enumerated().map { position, entry in
            let hasChildren = entries.indices.contains(position + 1) && entries[position + 1].level > entry.level
            return Heading(id: position, title: entry.title, level: entry.level, block: entry.block, hasChildren: hasChildren)
        }
    }

    private static func title(of block: ReadingBlock) -> String {
        let text = block.plainText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? untitled : String(text.prefix(maximumTitleLength))
    }

    // MARK: Busca

    /// Os achados de `query` no texto da nota (o que a tela mostra, sem a marcação), na ordem do texto, até `limit`.
    public func search(_ query: String, limit: Int = maximumHits) -> SearchOutcome {
        let matches = ReadingSearch.matches(of: query, in: blocks, limit: limit)
        guard !matches.isEmpty else { return .empty }

        let blockByID = Dictionary(blocks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var hits: [Hit] = []
        hits.reserveCapacity(matches.count)
        var cachedBlock: Int?
        var cachedText: [Character] = []
        var tops: Set<StretchID> = []
        for (position, match) in matches.enumerated() {
            if cachedBlock != match.block {
                cachedBlock = match.block
                cachedText = Array(blockByID[match.block]?.plainText ?? "")
            }
            let section = headingID(containing: match.block).map { headings[$0].title }
            hits.append(
                Hit(id: position, match: match, sectionTitle: section, snippet: Self.snippet(in: cachedText, around: match.range)))
            if let stretch = stretchByBlock[match.block] { tops.insert(stretch) }
        }
        var toOpen = tops
        for top in tops {
            for id in nestedIDs where top.isAncestor(of: id) { toOpen.insert(id) }
        }
        return SearchOutcome(hits: hits, isCapped: matches.count >= limit, stretchesToOpen: toOpen)
    }

    /// O trecho em volta do achado: até `before` caracteres antes e `after` depois, quebras de linha viradas em espaço e
    /// reticências onde o texto continua.
    static func snippet(in text: [Character], around range: Range<Int>, before: Int = 30, after: Int = 60) -> String {
        guard range.lowerBound >= 0, range.lowerBound <= range.upperBound, range.upperBound <= text.count else { return "" }
        let start = max(0, range.lowerBound - before)
        let end = min(text.count, range.upperBound + after)
        let piece = String(text[start..<end]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start > 0 ? "…" : "") + piece + (end < text.count ? "…" : "")
    }
}
