import StretchText

/// Só a escolha do leitor é persistida. As versões anteriores guardavam os abertos.
public struct OpenStretchMemory: Codable, Equatable, Sendable {
    /// Teto de identificadores persistidos por nota para conter memória e regravação em `view-state.json`.
    public static let maximumIDCount = 4_096
    /// Profundidade máxima aceita para o caminho de um ``StretchID``.
    public static let maximumDepth = 16
    /// Teto de elementos brutos lidos de uma lista JSON antes de interromper (evita trabalho excessivo com duplicatas repetidas).
    private static let maximumDecodedElements = 16_384
    /// Tamanho máximo aceito para o hash SHA-256 textual do corpo.
    public static let maximumSourceHashLength = 128

    /// Mesmo hash de ``KeySentenceRecord``.
    public var sourceHash: String
    /// Em ordem de documento.
    public var openIDs: [StretchID]
    public var closedIDs: [StretchID]?

    public init(source: String, openIDs: some Collection<StretchID>) {
        self.sourceHash = KeySentenceRecord.hash(of: source)
        self.openIDs = Self.sanitize(openIDs)
    }

    public init(source: String, closedIDs: Set<StretchID>) {
        self.sourceHash = KeySentenceRecord.hash(of: source)
        self.openIDs = []
        self.closedIDs = Self.sanitize(closedIDs)
    }

    /// Guarda os parágrafos recolhidos e também o complemento em `openIDs` quando o documento está disponível,
    /// preservando a escolha caso o mural seja aberto numa build anterior (que lê apenas `openIDs`).
    /// Quando todos os trechos estão recolhidos, `openIDs` fica vazio e `closedIDs` preserva a escolha nas builds atuais.
    public init(source: String, closedIDs: Set<StretchID>, allIDs: some Collection<StretchID>) {
        self.sourceHash = KeySentenceRecord.hash(of: source)
        let valid = Set(allIDs.filter { $0.depth <= Self.maximumDepth })
        let sanitizedClosed = Self.sanitize(valid.intersection(closedIDs))
        self.closedIDs = sanitizedClosed
        self.openIDs = Self.sanitize(valid.subtracting(sanitizedClosed))
    }

    private init(sourceHash: String, openIDs: [StretchID], closedIDs: [StretchID]?) {
        self.sourceHash = sourceHash
        self.openIDs = openIDs
        self.closedIDs = closedIDs
    }

    enum CodingKeys: String, CodingKey {
        case sourceHash, openIDs, closedIDs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sourceHash = try container.decode(String.self, forKey: .sourceHash)
        guard !sourceHash.isEmpty, sourceHash.count <= Self.maximumSourceHashLength else {
            throw DecodingError.dataCorruptedError(
                forKey: .sourceHash, in: container, debugDescription: "sourceHash inválido ou longo demais")
        }
        let openIDs = Self.decodeSanitizedIDs(from: container, forKey: .openIDs) ?? []
        let closedIDs = Self.decodeSanitizedIDs(from: container, forKey: .closedIDs)
        self.init(sourceHash: sourceHash, openIDs: openIDs, closedIDs: closedIDs)
    }

    /// Devolve uma cópia deduplicada, ordenada e limitada aos tetos de quantidade e profundidade.
    public func sanitized() -> OpenStretchMemory {
        OpenStretchMemory(
            sourceHash: sourceHash,
            openIDs: Self.sanitize(openIDs),
            closedIDs: closedIDs.map(Self.sanitize)
        )
    }

    /// Remove identificadores que não existem no documento atual, mantendo `openIDs` e `closedIDs` coerentes.
    public func pruned(for result: FoldResult) -> OpenStretchMemory? {
        guard matches(result.segmentation.source) else { return nil }
        let valid = Set(result.document.stretchIDs)
        if let closedIDs {
            let keptClosed = Self.sanitize(valid.intersection(closedIDs))
            guard !keptClosed.isEmpty else { return nil }
            let keptOpen = Self.sanitize(valid.subtracting(keptClosed))
            return OpenStretchMemory(sourceHash: sourceHash, openIDs: keptOpen, closedIDs: keptClosed)
        }
        let keptOpen = Self.sanitize(valid.intersection(openIDs))
        guard !keptOpen.isEmpty else { return nil }
        return OpenStretchMemory(sourceHash: sourceHash, openIDs: keptOpen, closedIDs: nil)
    }

    public func collapsed(in result: FoldResult) -> Set<StretchID> {
        guard matches(result.segmentation.source) else { return [] }
        let valid = Set(result.document.stretchIDs)
        if let closedIDs { return valid.intersection(closedIDs) }
        return openIDs.isEmpty ? [] : valid.subtracting(openIDs)
    }

    public func matches(_ source: String) -> Bool {
        sourceHash == KeySentenceRecord.hash(of: source)
    }

    private static func sanitize(_ ids: some Collection<StretchID>) -> [StretchID] {
        var unique = Set<StretchID>()
        unique.reserveCapacity(min(ids.count, maximumIDCount))
        for id in ids where id.depth <= maximumDepth {
            unique.insert(id)
            if unique.count >= maximumIDCount { break }
        }
        return unique.sorted()
    }

    /// Lê a coleção de `StretchID` com teto de elementos brutos e descartando entradas malformadas sem falhar o estado inteiro.
    private static func decodeSanitizedIDs(
        from container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys
    ) -> [StretchID]? {
        guard container.contains(key), (try? container.decodeNil(forKey: key)) != true else { return nil }
        guard var list = try? container.nestedUnkeyedContainer(forKey: key) else { return nil }
        var unique = Set<StretchID>()
        var readCount = 0
        while !list.isAtEnd, readCount < maximumDecodedElements, unique.count < maximumIDCount {
            readCount += 1
            let entry = (try? list.decode(FailableStretchID.self)) ?? FailableStretchID(id: nil)
            if let id = entry.id {
                unique.insert(id)
            }
        }
        return unique.sorted()
    }
}

private struct FailableStretchID: Decodable {
    let id: StretchID?

    init(id: StretchID?) {
        self.id = id
    }

    init(from decoder: any Decoder) {
        guard let raw = try? decoder.singleValueContainer().decode(String.self),
            let parsed = StretchID(raw),
            parsed.depth <= OpenStretchMemory.maximumDepth
        else {
            id = nil
            return
        }
        id = parsed
    }
}
