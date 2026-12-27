import StretchText

/// A busca só revela os parágrafos recolhidos. A memória guarda apenas a escolha da pessoa.
struct ParagraphFolds: Equatable {
    private(set) var closed: Set<StretchID> = []
    private(set) var searchOpened: Set<StretchID> = []

    var hidden: Set<StretchID> { closed.subtracting(searchOpened) }

    mutating func search(_ matches: Set<StretchID>) {
        searchOpened = closed.intersection(matches)
    }

    mutating func toggle(_ id: StretchID) {
        if searchOpened.remove(id) != nil { return }
        if !closed.insert(id).inserted { closed.remove(id) }
    }
}
