import StretchText

/// A busca só revela os parágrafos recolhidos. A memória guarda apenas a escolha da pessoa.
struct ParagraphFolds: Equatable {
    private(set) var closed: Set<StretchID> = []
    private(set) var searchOpened: Set<StretchID> = []

    var hidden: Set<StretchID> { closed.subtracting(searchOpened) }

    mutating func search(_ matches: Set<StretchID>) {
        searchOpened = closed.intersection(matches)
    }

    /// Escolher um achado mostra o parágrafo dele, mesmo que a pessoa o tenha recolhido durante a busca.
    mutating func reveal(_ id: StretchID) {
        if closed.contains(id) { searchOpened.insert(id) }
    }

    mutating func toggle(_ id: StretchID) {
        if searchOpened.remove(id) != nil { return }
        if !closed.insert(id).inserted { closed.remove(id) }
    }
}
