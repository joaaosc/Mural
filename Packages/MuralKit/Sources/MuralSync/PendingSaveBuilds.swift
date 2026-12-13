#if DEBUG
/// As gravações cujo registro o coordenador está montando agora, e as que voltaram à fila durante a montagem, para o motor não tirar
/// da fila uma gravação que a pessoa refez enquanto ele esperava: o coordenador pode ter lido o mural antes dela. O motor guarda uma
/// pendência por registro, e a reposta é igual à que já estava; só a marca feita na entrada (`noteQueued`) as distingue.
///
/// Conta as montagens em curso de cada registro: duas ao mesmo tempo (dois envios, ou um lote pedido enquanto outro monta) não
/// apagam a marca uma da outra; ela só some quando a última termina. Também marca a fila de antes enquanto o motor espera o
/// coordenador tratar um evento (`beginWaiting`).
struct PendingSaveBuilds {
    private var inProgress: [CloudRecordID: Int] = [:]
    private var requeued = Set<CloudRecordID>()

    mutating func begin(_ id: CloudRecordID) {
        inProgress[id, default: 0] += 1
    }

    mutating func end(_ id: CloudRecordID) {
        guard let count = inProgress[id] else { return }
        if count > 1 {
            inProgress[id] = count - 1
        } else {
            inProgress[id] = nil
            requeued.remove(id)
        }
    }

    /// Marca as gravações de `changes` cujo registro está sendo montado: entraram na fila de novo durante a espera.
    mutating func noteQueued(_ changes: some Sequence<PendingChange>) {
        for case .save(let id) in changes where inProgress[id] != nil { requeued.insert(id) }
    }

    /// Se a gravação de `id` voltou à fila desde que alguma montagem em curso dela começou.
    func wasRequeued(_ id: CloudRecordID) -> Bool {
        requeued.contains(id)
    }

    /// Marca as gravações de `before` enquanto o motor espera o coordenador tratar um evento; devolve o que `endWaiting` desfaz.
    mutating func beginWaiting(on before: Set<PendingChange>) -> [CloudRecordID] {
        let ids = before.compactMap { change -> CloudRecordID? in if case .save(let id) = change { id } else { nil } }
        for id in ids { begin(id) }
        return ids
    }

    mutating func endWaiting(_ ids: [CloudRecordID]) {
        for id in ids { end(id) }
    }

    /// `before` sem as gravações que voltaram à fila durante a espera: a pessoa as refez, e não contam como velhas na troca.
    func unrequeued(_ before: Set<PendingChange>) -> Set<PendingChange> {
        before.filter { change in if case .save(let id) = change { !wasRequeued(id) } else { true } }
    }
}
#endif
