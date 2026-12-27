import StretchText

/// Só a escolha do leitor é persistida. As versões anteriores guardavam os abertos.
public struct OpenStretchMemory: Codable, Equatable, Sendable {
    /// Mesmo hash de ``KeySentenceRecord``.
    public var sourceHash: String
    /// Em ordem de documento.
    public var openIDs: [StretchID]
    public var closedIDs: [StretchID]?

    public init(source: String, openIDs: some Collection<StretchID>) {
        self.sourceHash = KeySentenceRecord.hash(of: source)
        self.openIDs = openIDs.sorted()
    }

    public init(source: String, closedIDs: Set<StretchID>) {
        self.sourceHash = KeySentenceRecord.hash(of: source)
        self.openIDs = []
        self.closedIDs = closedIDs.sorted()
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
}
