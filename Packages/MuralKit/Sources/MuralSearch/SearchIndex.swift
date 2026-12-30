import Foundation
import MuralKit

/// Índice de busca em memória. É um ator para a varredura e a montagem dos documentos saírem do ator principal.
public actor SearchIndex {
    /// O documento com tudo já normalizado uma vez, para a consulta só comparar texto.
    private struct Entry {
        let document: SearchDocument
        let titleKey: String
        let haystack: String
        let fieldKeys: [SearchField: String]
        let tagKeys: [String]
        let boardKey: String
        let pathKeys: [String]
        /// O texto do PDF ou EPUB do cartão, quando já foi extraído.
        let content: IndexedDocumentText?

        init(_ document: SearchDocument, content: IndexedDocumentText? = nil) {
            self.document = document
            self.content = content
            let keys = document.fields.mapValues { TagName.key($0) }
            fieldKeys = keys
            titleKey = TagName.key(document.title)
            haystack = ([titleKey] + SearchField.allCases.compactMap { keys[$0] }).joined(separator: "\n")
            tagKeys = document.tags.map { TagName.key($0) }
            boardKey = TagName.key(document.boardName)
            pathKeys = document.path.map { TagName.key($0) }
        }
    }

    /// Uma palavra ou frase que pontua e é realçada. `field` vale quando um operador (`título:`, `texto:`…) a prendeu a um campo.
    private struct Needle: Hashable {
        let value: String
        let field: SearchField?

        /// Sem campo preso, vale em todos.
        func applies(to other: SearchField) -> Bool { field == nil || field == other }
    }

    private static let snippetLength = 80
    /// Ordem em que um campo vira o "onde achou" mostrado na linha do resultado.
    private static let snippetPriority: [SearchField] = [
        .caption, .text, .tags, .label, .checklist, .link, .reminder, .music, .contact, .fileReference, .appLink, .table, .plot,
        .embedded,
    ]
    private static let highlightOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// Teto do texto de documentos no índice (original mais chaves), somando todos: com 3 MiB por arquivo, cerca de 40
    /// livros grandes. Passou disso, o documento novo fica sem texto na busca (o resto do cartão continua achável).
    public static let maximumDocumentBytes = 80 * 1024 * 1024

    private var entries: [BoardID: [Entry]] = [:]
    /// O texto dos documentos fora de `entries`, para sobreviver a `replace` (o mural é relido a cada mudança, o PDF não).
    private var contents: [SearchDocument.ID: IndexedDocumentText] = [:]
    private enum RejectionReason {
        case imageLimit
        case documentLimit
    }

    private struct Rejection {
        let source: String
        let reason: RejectionReason
    }

    /// A fonte (`IndexedDocumentText.source`) do texto que não coube no teto e qual limite o recusou: sem isso o indexador
    /// releria o arquivo inteiro a cada atualização do mural só para ser recusado de novo.
    private var rejectedSources: [SearchDocument.ID: Rejection] = [:]

    private var images: [SearchDocument.ID: ImageRequest] = [:]
    private let imageByteLimit: Int
    private let documentByteLimit: Int

    public init(documentByteLimit: Int = SearchIndex.maximumDocumentBytes, imageByteLimit: Int = 8 * 1_024 * 1_024) {
        self.imageByteLimit = imageByteLimit
        self.documentByteLimit = documentByteLimit
    }

    public var indexedBoardIDs: Set<BoardID> { Set(entries.keys) }

    public func replace(boardID: BoardID, board: Board, name: String, updatedAt: Date) {
        replace(boardID: boardID, documents: SearchDocument.documents(for: board, boardID: boardID, boardName: name, updatedAt: updatedAt))
    }

    public func replace(boardID: BoardID, documents: [SearchDocument]) {
        let previous = memoryUsage()
        let names = Dictionary(documents.compactMap { doc in doc.imageFileName.map { (doc.id, $0) } }, uniquingKeysWith: { a, _ in a })
        for (id, image) in images where id.boardID == boardID && names[id] != image.job.fileName {
            images[id] = nil
            contents[id] = nil
            rejectedSources[id] = nil
        }
        for doc in documents where doc.kind == .card(.image) && images[doc.id] == nil {
            contents[doc.id] = nil
            rejectedSources[doc.id] = nil
        }
        entries[boardID] = documents.map { Entry($0, content: contents[$0.id]) }
        // O cartão que saiu do mural leva o texto do documento junto.
        let alive = Set(documents.map(\.id))
        let gone = contents.keys.filter { $0.boardID == boardID && !alive.contains($0) }
        for id in gone { contents[id] = nil }
        rejectedSources = rejectedSources.filter { $0.key.boardID != boardID || alive.contains($0.key) }
        // Memória liberada: o que foi recusado pelo teto que realmente abriu espaço ganha outra chance.
        let current = memoryUsage()
        clearRejections(freedDocuments: current.total < previous.total, freedImages: current.ocr < previous.ocr)
    }

    public func remove(boardID: BoardID) {
        let previous = memoryUsage()
        entries[boardID] = nil
        images = images.filter { $0.key.boardID != boardID }
        for id in contents.keys where id.boardID == boardID { contents[id] = nil }
        rejectedSources = rejectedSources.filter { $0.key.boardID != boardID }
        let current = memoryUsage()
        clearRejections(freedDocuments: current.total < previous.total, freedImages: current.ocr < previous.ocr)
    }

    struct ImageRequest: Sendable, Equatable {
        let job: DocumentTextIndexer.Job
        let stamp: ImageTextExtractor.Stamp?
        let generation = UUID()
    }

    /// A geração distingue até a volta ao mesmo arquivo depois de uma troca A → B → A.
    func registerImages(_ requests: [ImageRequest]) -> [ImageRequest] {
        var available: [ImageRequest] = []
        for request in requests {
            let job = request.job
            guard
                entries[job.id.boardID]?.contains(where: {
                    $0.document.id == job.id && $0.document.kind == .card(.image) && $0.document.imageFileName == job.fileName
                }) == true
            else { continue }
            if let previous = images[job.id], previous.job == job, previous.stamp == request.stamp {
                if request.stamp != nil { available.append(previous) }
                continue
            }
            images[job.id] = request
            if documentTextSource(for: job.id) != nil { setDocumentText(nil, for: job.id) }
            if request.stamp != nil { available.append(request) }
        }
        // Um arquivo no fim da lista pode liberar espaço para uma imagem anterior.
        return available.filter { needsImage($0) }
    }

    func needsImage(_ request: ImageRequest) -> Bool {
        images[request.job.id] == request && documentTextSource(for: request.job.id) == nil
    }

    func publishImage(_ text: IndexedDocumentText, source: ImageTextExtractor.Source, request: ImageRequest) -> Bool {
        guard !Task.isCancelled, images[request.job.id] == request, request.stamp == source.stamp, source.isCurrent(),
            text.text.kind == .image, text.source == source.key.value
        else { return false }
        return store(text, for: request.job.id)
    }

    /// Quando o teto de memória já está cheio, recusa antes do Vision para não queimar CPU em textos que serão descartados.
    func rejectImageIfFull(source: ImageTextExtractor.Source, request: ImageRequest) -> Bool {
        guard !Task.isCancelled, images[request.job.id] == request, request.stamp == source.stamp, source.isCurrent() else {
            return false
        }
        let usage = memoryUsage(excluding: request.job.id)
        let imageFull = usage.ocr >= imageByteLimit
        let documentFull = usage.total >= documentByteLimit
        guard imageFull || documentFull else { return false }
        rejectedSources[request.job.id] = Rejection(source: source.key.value, reason: imageFull ? .imageLimit : .documentLimit)
        return true
    }

    /// Põe (ou, com `nil`, tira) o texto do PDF ou EPUB de um cartão que já está no índice. Devolve `false` quando o cartão
    /// não está no índice (nada muda) ou o texto não cabe no teto de memória: aí a fonte recusada é lembrada
    /// (`documentTextSource`) e o texto antigo do cartão sai, porque é de uma versão do arquivo que já não existe.
    @discardableResult
    public func setDocumentText(_ text: IndexedDocumentText?, for id: SearchDocument.ID) -> Bool {
        guard text?.text.kind != .image, text == nil || images[id] == nil else { return false }
        return store(text, for: id)
    }

    private func store(_ text: IndexedDocumentText?, for id: SearchDocument.ID) -> Bool {
        guard let position = entries[id.boardID]?.firstIndex(where: { $0.document.id == id }) else { return false }
        if let text, (text.text.kind == .image) != (entries[id.boardID]?[position].document.kind == .card(.image)) { return false }
        let previous = memoryUsage()
        var stored = text
        var rejectionReason: RejectionReason?
        var evicted = Set<SearchDocument.ID>()
        if let text {
            let others = memoryUsage(excluding: id)
            var total = text.byteCount + others.total
            let ocr = (text.text.kind == .image ? text.byteCount : 0) + others.ocr
            // Um livro tem prioridade mesmo quando o OCR chegou primeiro.
            if text.text.kind != .image, total > documentByteLimit, total - ocr <= documentByteLimit {
                let candidates = contents.compactMap { other, content -> (SearchDocument.ID, IndexedDocumentText)? in
                    other != id && content.text.kind == .image ? (other, content) : nil
                }
                for (other, content) in candidates {
                    total -= content.byteCount
                    evictImage(other, source: content.source)
                    evicted.insert(other)
                    if total <= documentByteLimit { break }
                }
            }
            let exceedsImage = text.text.kind == .image && ocr > imageByteLimit
            let exceedsDocument = total > documentByteLimit
            if exceedsImage || exceedsDocument {
                stored = nil
                rejectionReason = exceedsImage ? .imageLimit : .documentLimit
            }
        }
        contents[id] = stored
        // Montado antes de gravar: ler e gravar `entries` na mesma expressão é conflito de acesso.
        let rebuilt = Entry(entries[id.boardID]![position].document, content: stored)
        entries[id.boardID]![position] = rebuilt
        let current = memoryUsage()
        clearRejections(freedDocuments: current.total < previous.total, freedImages: current.ocr < previous.ocr, keeping: evicted)
        rejectedSources[id] =
            if stored == nil, let text, let rejectionReason {
                Rejection(source: text.source, reason: rejectionReason)
            } else {
                nil
            }
        return text == nil || stored != nil
    }

    /// Tira o OCR de uma imagem para abrir espaço a um documento e já marca a fonte como recusada, evitando reprocessamento em laço.
    private func evictImage(_ id: SearchDocument.ID, source: String) {
        contents[id] = nil
        rejectedSources[id] = Rejection(source: source, reason: .documentLimit)
        guard let position = entries[id.boardID]?.firstIndex(where: { $0.document.id == id }) else { return }
        let rebuilt = Entry(entries[id.boardID]![position].document, content: nil)
        entries[id.boardID]![position] = rebuilt
    }

    private func memoryUsage(excluding excluded: SearchDocument.ID? = nil) -> (total: Int, ocr: Int) {
        var total = 0
        var ocr = 0
        for (other, content) in contents where other != excluded {
            total += content.byteCount
            if content.text.kind == .image { ocr += content.byteCount }
        }
        return (total, ocr)
    }

    private func clearRejections(freedDocuments: Bool, freedImages: Bool, keeping preserved: Set<SearchDocument.ID> = []) {
        guard freedDocuments || freedImages else { return }
        rejectedSources = rejectedSources.filter { id, rejection in
            if preserved.contains(id) { return true }
            return switch rejection.reason {
            case .documentLimit: !(freedDocuments || freedImages)
            case .imageLimit: !freedImages
            }
        }
    }

    /// De onde veio o texto do cartão que o índice já tratou (`IndexedDocumentText.source`): o guardado ou, se não coube no teto,
    /// o recusado. `nil` quando nunca foi tratado. O indexador pula o arquivo quando a fonte atual é igual a esta.
    public func documentTextSource(for id: SearchDocument.ID) -> String? {
        contents[id]?.source ?? rejectedSources[id]?.source
    }

    public func tagSummary() -> [TagSummary] {
        var counts: [String: TagSummary] = [:]
        // Ordem fixa dos murais para "a primeira grafia vista" não variar de uma chamada para outra.
        for boardID in entries.keys.sorted(by: { $0.description < $1.description }) {
            for entry in entries[boardID] ?? [] {
                for name in entry.document.tags {
                    let key = TagName.key(name)
                    counts[key, default: TagSummary(name: name, count: 0)].count += 1
                }
            }
        }
        return counts.values.sorted {
            $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Todos os murais com algum documento que passa na consulta, sem o corte de `search(limit:)`. A galeria precisa do conjunto
    /// completo: com o corte, um mural com resultado fora dos primeiros 200 sumiria dela.
    public func boardIDs(matching query: SearchQuery, in scope: BoardID? = nil) -> Set<BoardID> {
        guard !query.isEmpty else { return [] }
        var found = Set<BoardID>()
        for (boardID, boardEntries) in entries
        where (scope == nil || scope == boardID) && boardEntries.contains(where: { Self.passes($0, query) }) {
            found.insert(boardID)
        }
        return found
    }

    /// Com `scope`, só os documentos daquele mural entram (e contam para o corte de `limit`).
    public func search(_ query: SearchQuery, limit: Int = 200, in scope: BoardID? = nil) -> SearchResults {
        guard !query.isEmpty else { return .empty }
        let positives = query.alternatives.map(Self.positives)

        // shortcut: varredura linear de todos os documentos a cada consulta; indexar por palavra quando passar de ~100 mil cartões
        var matched: [(entry: Entry, score: Int, sides: [Int])] = []
        for (boardID, boardEntries) in entries where scope == nil || scope == boardID {
            for entry in boardEntries {
                let sides = query.alternatives.indices.filter { Self.passes(entry, query.alternatives[$0]) }
                // Com mais de um lado casando, vale a pontuação do melhor.
                guard let best = sides.map({ Self.score(entry, positives[$0]) }).max() else { continue }
                matched.append((entry, best, sides))
            }
        }
        matched.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.entry.document.updatedAt != rhs.entry.document.updatedAt {
                return lhs.entry.document.updatedAt > rhs.entry.document.updatedAt
            }
            let order = lhs.entry.document.title.localizedStandardCompare(rhs.entry.document.title)
            if order != .orderedSame { return order == .orderedAscending }
            // Último desempate, só para a ordem não depender da ordem do dicionário.
            return "\(lhs.entry.document.id)" < "\(rhs.entry.document.id)"
        }

        let total = matched.count
        // Os realces só são calculados para quem sobrou depois do corte.
        let hits = matched.prefix(max(limit, 0)).map { match in
            // Realça o que veio dos lados que casaram, sem repetir palavra (uma palavra repetida na consulta realçaria cada ocorrência
            // várias vezes, e o custo cresceria com palavras da consulta × ocorrências).
            var seen = Set<Needle>()
            let terms = match.sides.flatMap { positives[$0] }.filter { seen.insert($0).inserted }
            return Self.hit(match.entry, score: match.score, terms: terms)
        }

        var order: [BoardID] = []
        var byBoard: [BoardID: [SearchHit]] = [:]
        for hit in hits {
            let boardID = hit.document.boardID
            if byBoard[boardID] == nil { order.append(boardID) }
            byBoard[boardID, default: []].append(hit)
        }
        let groups = order.map { id in
            SearchResultGroup(boardID: id, boardName: byBoard[id]?.first?.document.boardName ?? "", hits: byBoard[id] ?? [])
        }
        return SearchResults(groups: groups, totalHits: total, isTruncated: total > hits.count)
    }

    // MARK: Filtro e pontuação

    /// As palavras e frases de um lado: as que pontuam e são realçadas.
    private static func positives(_ terms: [SearchQuery.Term]) -> [Needle] {
        terms.compactMap { term -> Needle? in
            switch term {
            case .word(let value), .phrase(let value): Needle(value: value, field: nil)
            case .field(let field, let value): Needle(value: value, field: field)
            default: nil
            }
        }
    }

    private static func passes(_ entry: Entry, _ query: SearchQuery) -> Bool {
        query.alternatives.contains { passes(entry, $0) }
    }

    private static func passes(_ entry: Entry, _ terms: [SearchQuery.Term]) -> Bool {
        for term in terms {
            let ok: Bool
            switch term {
            case .word(let value), .phrase(let value): ok = entry.haystack.contains(value) || entry.content?.contains(value) == true
            case .excluded(let value): ok = !entry.haystack.contains(value) && entry.content?.contains(value) != true
            case .tag(let value): ok = entry.tagKeys.contains { $0.hasPrefix(value) }
            case .board(let value): ok = entry.boardKey.contains(value)
            case .folder(let value): ok = entry.pathKeys.contains { $0.contains(value) }
            case .kind(let filter):
                switch (filter, entry.document.kind) {
                case (.card(let wanted), .card(let kind)): ok = wanted == kind
                case (.freeText, .freeText): ok = true
                default: ok = false
                }
            case .color(let color): ok = entry.document.colorTag == color
            case .has(let content): ok = has(entry, content)
            case .field(let field, let value): ok = (field == .title ? entry.titleKey : entry.fieldKeys[field])?.contains(value) ?? false
            }
            if !ok { return false }
        }
        return true
    }

    /// "Tem legenda?" e "tem link?" é só ver se o campo existe: `SearchDocument.compact` não guarda campo vazio.
    private static func has(_ entry: Entry, _ content: SearchQuery.ContentFilter) -> Bool {
        let document = entry.document
        return switch content {
        case .attachment: document.attachmentCount > 0
        case .link: entry.fieldKeys[.link] != nil
        case .tag: !document.tags.isEmpty
        case .caption: entry.fieldKeys[.caption] != nil
        case .task: document.openTaskCount + document.doneTaskCount > 0
        case .openTask: document.openTaskCount > 0
        case .doneTask: document.doneTaskCount > 0
        case .highlight: document.highlightCount > 0
        }
    }

    private static func score(_ entry: Entry, _ needles: [Needle]) -> Int {
        let titleKey = entry.titleKey
        var total = entry.document.kind == .board ? 5 : 0
        for needle in needles {
            let term = needle.value
            var best = 0
            if needle.applies(to: .title), titleKey.hasPrefix(term) {
                best = 40
            } else if needle.applies(to: .title), titleKey.contains(term) {
                best = 20
            } else {
                for (field, key) in entry.fieldKeys where field != .title && needle.applies(to: field) && key.contains(term) {
                    switch field {
                    case .tags: best = max(best, 15)
                    case .caption, .label: best = max(best, 10)
                    default: best = max(best, 5)
                    }
                }
                // O texto do documento vale como um campo comum, mas só para termo sem campo preso.
                if best == 0, needle.field == nil, entry.content?.contains(term) == true { best = 5 }
            }
            total += best
        }
        return total
    }

    // MARK: Realce e trecho

    private static func hit(_ entry: Entry, score: Int, terms: [Needle]) -> SearchHit {
        let document = entry.document
        // Termo preso a um campo só é realçado nele.
        let titleMatches = terms.filter { $0.applies(to: .title) }.flatMap { ranges(of: $0.value, in: document.title) }
            .sorted { $0.lowerBound < $1.lowerBound }
        for field in snippetPriority {
            guard let text = document.fields[field] else { continue }
            let found = terms.filter { $0.applies(to: field) }.flatMap { ranges(of: $0.value, in: text) }
                .sorted { $0.lowerBound < $1.lowerBound }
            if !found.isEmpty {
                return SearchHit(
                    document: document, score: score, field: field, snippet: snippet(in: text, matches: found),
                    titleMatches: titleMatches)
            }
        }
        return documentHit(entry, score: score, terms: terms, titleMatches: titleMatches)
            ?? SearchHit(document: document, score: score, field: nil, snippet: nil, titleMatches: titleMatches)
    }

    /// O achado no texto do PDF ou EPUB: o trecho do primeiro pedaço (página ou capítulo) em que algum termo aparece.
    private static func documentHit(_ entry: Entry, score: Int, terms: [Needle], titleMatches: [Range<String.Index>]) -> SearchHit? {
        let plain = terms.filter { $0.field == nil }
        guard let content = entry.content, let first = content.firstSegment(containingAnyOf: plain.map(\.value)) else { return nil }
        let segment = content.text.segments[first]
        let found = plain.flatMap { ranges(of: $0.value, in: segment.text) }.sorted { $0.lowerBound < $1.lowerBound }
        guard !found.isEmpty else { return nil }
        if content.text.kind == .image {
            guard titleMatches.isEmpty else { return nil }
            return SearchHit(
                document: entry.document, score: score, field: .imageText, snippet: snippet(in: segment.text, matches: found),
                titleMatches: titleMatches)
        }
        return SearchHit(
            document: entry.document, score: score, field: .documentText, snippet: snippet(in: segment.text, matches: found),
            titleMatches: titleMatches,
            location: SearchLocation(kind: content.text.kind, index: segment.index, label: segment.label))
    }

    /// Todas as ocorrências, sem diferenciar maiúsculas, acentos e largura, nas coordenadas do texto original.
    private static func ranges(of term: String, in text: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex, let found = text.range(of: term, options: highlightOptions, range: start..<text.endIndex) {
            result.append(found)
            // Avança ao menos um caractere para uma ocorrência vazia não prender o laço.
            start = found.isEmpty ? text.index(after: found.lowerBound) : found.upperBound
        }
        return result
    }

    /// Janela de até `snippetLength` caracteres em volta da primeira ocorrência, cortada em limite de palavra quando dá.
    private static func snippet(in text: String, matches: [Range<String.Index>]) -> SearchSnippet {
        let first = matches[0]
        let matchLength = text.distance(from: first.lowerBound, to: first.upperBound)
        let room = max(0, snippetLength - matchLength)
        let availableAfter = text.distance(from: first.upperBound, to: text.endIndex)
        let availableBefore = text.distance(from: text.startIndex, to: first.lowerBound)
        let after = min(availableAfter, room - min(availableBefore, room / 4))
        let before = min(availableBefore, room - after)

        var start = text.index(first.lowerBound, offsetBy: -before)
        var end = text.index(first.upperBound, offsetBy: after)
        if start > text.startIndex, !text[text.index(before: start)].isWhitespace,
            let space = text[start..<first.lowerBound].firstIndex(where: \.isWhitespace)
        {
            start = text.index(after: space)
        }
        if end < text.endIndex, !text[end].isWhitespace,
            let space = text[first.upperBound..<end].lastIndex(where: \.isWhitespace)
        {
            end = space
        }

        let prefix = start > text.startIndex ? "…" : ""
        let suffix = end < text.endIndex ? "…" : ""
        // Quebra de linha vira espaço, um caractere por um.
        let body = String(text[start..<end].map { $0.isNewline ? " " : $0 })
        let shown = prefix + body + suffix
        // As posições são medidas em bytes (UTF-8) e aplicadas em `shown`: o espaço (ou a reticência) pode se fundir com um
        // acento solto que vem depois e virar UM `Character`, então contar caracteres de `text` e andar em `shown` passava do fim.
        let utf8 = shown.utf8
        func shownIndex(of index: String.Index) -> String.Index? {
            let bytes = text[start..<index].reduce(prefix.utf8.count) { $0 + ($1.isNewline ? 1 : String($1).utf8.count) }
            return utf8.index(utf8.startIndex, offsetBy: bytes, limitedBy: utf8.endIndex)
        }
        let mapped = matches.filter { $0.lowerBound >= start && $0.upperBound <= end }.compactMap { range -> Range<String.Index>? in
            guard let from = shownIndex(of: range.lowerBound), let to = shownIndex(of: range.upperBound) else { return nil }
            return from..<to
        }
        return SearchSnippet(text: shown, matches: mapped)
    }
}
