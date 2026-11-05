import Foundation

/// Uma ligação entre dois cartões do mural (`Board.connectors`): uma linha, com ou sem seta, que sai de um cartão e chega a outro.
///
/// A ligação guarda só os ids dos dois cartões, nunca uma posição: quando um cartão se move, a linha vai junto com ele. Não tem
/// largura própria; a espessura é a da tela, a mesma em todas as ligações. As regras (pontas que existem, nada de ligar um cartão
/// a ele mesmo, uma ligação por sentido de cada par de cartões) ficam em `Board.isValidConnector(_:)`.
///
/// No arquivo, a leitura é estrita como no resto do formato: sem `id`, `from`, `to`, `head` ou `createdAt`, ou com uma ponta de
/// seta desconhecida, o mural não abre. Só a cor é opcional, e a chave fica de fora quando é a padrão.
public struct BoardConnector: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// Onde a linha tem ponta de seta. Guardada pelo nome (`"none"`, `"end"`, `"both"`).
    public enum Head: String, Codable, CaseIterable, Sendable {
        /// Linha simples, sem seta.
        case none
        /// Seta só na chegada (`to`): a ligação aponta de um cartão para o outro.
        case end
        /// Seta nas duas pontas.
        case both
    }

    public var id: UUID
    /// O cartão de onde a ligação sai (`BoardItem.id`).
    public var from: UUID
    /// O cartão aonde a ligação chega (`BoardItem.id`): é onde fica a seta com `head == .end`.
    public var to: UUID
    public var head: Head
    /// A cor da linha; `nil` usa a cor padrão da tela, que acompanha o claro e o escuro.
    public var color: InkColor?
    public var createdAt: Date

    public init(id: UUID = UUID(), from: UUID, to: UUID, head: Head = .end, color: InkColor? = nil, createdAt: Date = .now) {
        self.id = id
        self.from = from
        self.to = to
        self.head = head
        self.color = color
        self.createdAt = createdAt
    }

    /// A mesma ligação no sentido contrário: sai de onde chegava e chega de onde saía. O par de cartões não muda.
    public func reversed() -> BoardConnector {
        var copy = self
        copy.from = to
        copy.to = from
        return copy
    }

    /// Se a ligação tem uma ponta num destes cartões.
    public func touches(_ itemIDs: Set<UUID>) -> Bool {
        itemIDs.contains(from) || itemIDs.contains(to)
    }

    /// Se a ligação sai de `first` e chega a `second`: A→B e B→A são ligações diferentes e podem existir juntas.
    func connects(_ first: UUID, _ second: UUID) -> Bool {
        from == first && to == second
    }

    /// O par ordenado (de, para), para agrupar ligações repetidas no mesmo sentido.
    var endpoints: [UUID] { [from, to] }
}

// MARK: Regras e alterações

extension Board {
    /// Quantas ligações um mural guarda. A importação aplica o mesmo teto. Como na tinta, desfazer não olha o teto: devolve o que a
    /// pessoa tinha, e uma importação posterior corta as do fim que passam.
    public static let maximumConnectors = 5_000

    /// Por que uma ligação não pode ficar no mural.
    enum ConnectorRefusal: Equatable, Sendable {
        /// As duas pontas no mesmo cartão.
        case sameItem
        /// Uma das pontas não é um cartão do mural (nunca foi, ou foi apagado).
        case missingItem
        /// Já existe uma ligação neste sentido entre os dois cartões (a do sentido contrário não conta).
        case pairTaken
    }

    public func connector(id: UUID) -> BoardConnector? {
        connectors.first { $0.id == id }
    }

    /// Se a ligação pode ficar no mural como está: as duas pontas são cartões do mural (soltos ou dentro de pastas), diferentes
    /// entre si, e nenhuma outra ligação sai do mesmo cartão para o mesmo cartão (o sentido contrário pode existir). A ligação de mesmo id que já está no mural não conta como outra: é assim
    /// que `updateConnector(_:)` confere a versão nova. O teto (`maximumConnectors`) fica de fora, porque só vale para entrar.
    public func isValidConnector(_ connector: BoardConnector) -> Bool {
        connectorRefusal(for: connector) == nil
    }

    /// A regra que a ligação quebra (`isValidConnector(_:)`); `nil` se nenhuma.
    func connectorRefusal(for connector: BoardConnector) -> ConnectorRefusal? {
        guard connector.from != connector.to else { return .sameItem }
        guard items.contains(where: { $0.id == connector.from }), items.contains(where: { $0.id == connector.to }) else {
            return .missingItem
        }
        let taken = connectors.contains { $0.id != connector.id && $0.connects(connector.from, connector.to) }
        return taken ? .pairTaken : nil
    }

    /// As ligações de uma lista que as regras deixam ficar, na ordem em que estavam. Saem as de id repetido (só a primeira conta,
    /// como em `item(id:)`), as com uma ponta fora de `itemIDs` e as que ligam um cartão a ele mesmo; de um par ordenado (de, para) com mais de
    /// uma ligação fica só a mais antiga (empate: menor `id.uuidString`). A escolha do par não depende da ordem da lista: duas cópias
    /// do mesmo mural, com as ligações em outra ordem, ficam com as mesmas ligações.
    static func validConnectors(_ connectors: [BoardConnector], itemIDs: Set<UUID>) -> [BoardConnector] {
        var seenIDs = Set<UUID>()
        var candidates: [BoardConnector] = []
        candidates.reserveCapacity(connectors.count)
        for connector in connectors {
            guard seenIDs.insert(connector.id).inserted else { continue }
            guard connector.from != connector.to, itemIDs.contains(connector.from), itemIDs.contains(connector.to) else { continue }
            candidates.append(connector)
        }
        var oldest: [[UUID]: BoardConnector] = [:]
        for connector in candidates {
            if let current = oldest[connector.endpoints], !isCreatedBefore(connector, current) { continue }
            oldest[connector.endpoints] = connector
        }
        return candidates.filter { oldest[$0.endpoints]?.id == $0.id }
    }

    /// A ordem de criação das ligações, com o mesmo desempate dos cartões (`isCreatedBefore(_:_:)` de `BoardItem`).
    private static func isCreatedBefore(_ lhs: BoardConnector, _ rhs: BoardConnector) -> Bool {
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// As ligações com uma ponta num destes cartões: o que sai junto quando eles são apagados.
    public func connectorIDs(touching itemIDs: Set<UUID>) -> Set<UUID> {
        guard !itemIDs.isEmpty, !connectors.isEmpty else { return [] }
        var ids = Set<UUID>()
        for connector in connectors where connector.touches(itemIDs) { ids.insert(connector.id) }
        return ids
    }

    /// Põe uma ligação nova por cima das outras, no fim da lista.
    /// - Returns: `false`, sem alterar nada, se o mural já tem `maximumConnectors` ligações, se o id já está no mural ou se a
    ///   ligação quebra uma regra (`isValidConnector(_:)`).
    @discardableResult
    public mutating func addConnector(_ connector: BoardConnector) -> Bool {
        guard connectors.count < Self.maximumConnectors, !connectors.contains(where: { $0.id == connector.id }),
            isValidConnector(connector)
        else { return false }
        connectors.append(connector)
        formatVersion = requiredFormatVersion
        return true
    }

    /// Apaga as ligações com estes ids, de uma vez. Ids desconhecidos são ignorados. Sem ligação nenhuma, o mural volta à versão
    /// que o resto do conteúdo exige.
    /// - Returns: quantas ligações saíram; 0 sem alterar nada.
    @discardableResult
    public mutating func removeConnectors(ids: Set<UUID>) -> Int {
        guard !ids.isEmpty, connectors.contains(where: { ids.contains($0.id) }) else { return 0 }
        let before = connectors.count
        connectors.removeAll { ids.contains($0.id) }
        formatVersion = requiredFormatVersion
        return before - connectors.count
    }

    /// Troca a ligação de mesmo id por esta, no mesmo lugar da lista: outra ponta de seta, outra cor ou o sentido invertido
    /// (`BoardConnector.reversed()`). Trocar uma ponta de cartão também vale, se a ligação continua dentro das regras.
    /// - Returns: `false`, sem alterar nada, se não há ligação com esse id, se ela já estava assim ou se a versão nova quebra uma
    ///   regra (`isValidConnector(_:)`).
    @discardableResult
    public mutating func updateConnector(_ connector: BoardConnector) -> Bool {
        guard let index = connectors.firstIndex(where: { $0.id == connector.id }), connectors[index] != connector,
            isValidConnector(connector)
        else { return false }
        connectors[index] = connector
        formatVersion = requiredFormatVersion
        return true
    }
}
