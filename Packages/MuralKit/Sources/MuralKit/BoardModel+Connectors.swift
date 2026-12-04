import Foundation

/// Ligações entre cartões: ligar dois cartões, apagar ligações e mudar a ponta de seta, a cor e o sentido.
///
/// Para desfazer, o "antes" de uma ligação nova é `BoardEdit.Snapshot.absent(connectorIDs:)` com o id devolvido por
/// `addConnector(from:to:)`; nas outras, `snapshot(connectorIDs:)`. Apagar um cartão não precisa citar as ligações dele: o
/// instante dos cartões já as leva (`snapshot(itemIDs:...)`).
@MainActor
extension BoardModel {
    /// Liga dois cartões com uma seta que chega em `to` (`BoardConnector.Head.end`), na cor padrão da tela, por cima das outras
    /// ligações. Regras em `Board.addConnector`: os dois cartões existem e são diferentes, e o par ainda não tem ligação, em
    /// nenhum sentido.
    /// - Returns: a ligação criada; `nil` quando ela não entrou, com `lastError` explicando o motivo (mural só para ver,
    ///   persistência suspensa, mural cheio, cartão ligado a ele mesmo, cartão que já não está no mural ou par já ligado).
    @discardableResult
    public func addConnector(from: UUID, to: UUID) -> BoardConnector? {
        guard !isReadOnly else { return refuseEdit(nil) }
        // Como na tinta: com a gravação suspensa, a ligação sumiria ao fechar o mural sem a pessoa saber.
        guard !isPersistenceSuspended else {
            lastError = "Não foi possível ligar os cartões: a persistência está suspensa."
            return nil
        }
        guard board.connectors.count < Board.maximumConnectors else {
            lastError =
                "Este mural já tem o máximo de \(Board.maximumConnectors.formatted()) ligações. Apague algumas para ligar mais cartões."
            return nil
        }
        let connector = BoardConnector(from: from, to: to)
        if let refusal = board.connectorRefusal(for: connector) {
            lastError = Self.message(for: refusal)
            return nil
        }
        // Numa cópia: chamar o mutador direto em `board` dispararia o `didSet` (revisão nova e caches limpos) mesmo sem mudança.
        var candidate = board
        guard candidate.addConnector(connector) else { return nil }
        board = candidate
        persist()
        return connector
    }

    /// Apaga as ligações com estes ids; ids desconhecidos são ignorados.
    /// - Returns: `false` quando nenhuma ligação saiu, o mural é só para ver, a persistência está suspensa ou a gravação imediata
    ///   falhou (`lastError` explica os três últimos).
    @discardableResult
    public func removeConnectors(ids: Set<UUID>) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        var candidate = board
        guard candidate.removeConnectors(ids: ids) > 0 else { return false }
        let failure = "Não foi possível apagar as ligações"
        guard !isPersistenceSuspended else {
            lastError = "\(failure): a persistência está suspensa."
            return false
        }
        // Como em `removeStrokes`: no modo imediato, o mural sem as ligações é gravado antes de valer em memória; se a gravação
        // falha, a tela continua mostrando o que está no disco.
        if persistence == .immediate {
            do {
                try store.save(candidate)
            } catch {
                lastError = "\(failure): \(ErrorMessage.message(for: error))"
                return false
            }
        }
        board = candidate
        return true
    }

    /// Muda onde a ligação tem seta.
    /// - Returns: `false` quando a ligação não existe, já tinha essa ponta ou o mural é só para ver (`lastError` explica).
    @discardableResult
    public func setConnectorHead(_ head: BoardConnector.Head, id: UUID) -> Bool {
        changeConnector(id: id) { $0.head = head }
    }

    /// Muda a cor da ligação; `nil` volta à cor padrão da tela.
    /// - Returns: `false` quando a ligação não existe, já tinha essa cor ou o mural é só para ver (`lastError` explica).
    @discardableResult
    public func setConnectorColor(_ color: InkColor?, id: UUID) -> Bool {
        changeConnector(id: id) { $0.color = color }
    }

    /// Inverte o sentido da ligação: a seta passa a apontar para o cartão de onde ela saía.
    /// - Returns: `false` quando a ligação não existe, o mural é só para ver ou o sentido contrário já tem a sua ligação
    ///   (`lastError` explica os dois últimos).
    @discardableResult
    public func reverseConnector(id: UUID) -> Bool {
        if !isReadOnly, let connector = board.connector(id: id), board.connectorRefusal(for: connector.reversed()) == .pairTaken {
            lastError = "Já existe uma ligação neste sentido entre estes cartões."
            return false
        }
        return changeConnector(id: id) { $0 = $0.reversed() }
    }

    /// Aplica a mudança numa cópia da ligação e a guarda pelas regras de `Board.updateConnector` (nada muda se ela já estava
    /// assim). Grava como as outras alterações de campo, pelo `persist()`.
    private func changeConnector(id: UUID, _ change: (inout BoardConnector) -> Void) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var connector = board.connector(id: id) else { return false }
        change(&connector)
        var candidate = board
        guard candidate.updateConnector(connector) else { return false }
        board = candidate
        persist()
        return true
    }

    /// O aviso de `lastError` para uma ligação que as regras recusam.
    private static func message(for refusal: Board.ConnectorRefusal) -> String {
        switch refusal {
        case .sameItem: "Um cartão não pode ser ligado a ele mesmo."
        case .missingItem: "Não foi possível ligar os cartões: um deles não está mais no mural."
        case .pairTaken: "Estes cartões já estão ligados neste sentido."
        }
    }
}
