import StretchText

/// Os parágrafos dobrados que a BUSCA abriu para o realce cair no texto certo, separados dos que a pessoa abriu: só os primeiros
/// fecham de volta quando a busca deixa de atingi-los, e nenhum deles vai para a memória dos parágrafos abertos da sessão.
struct SearchOpenedStretches: Equatable {
    private(set) var ids: Set<StretchID> = []

    /// Leva o estado ao que a busca precisa: abre os trechos de `target` que estão fechados (um já aberto pela pessoa continua
    /// dela) e fecha os que a busca abriu antes e já não atinge. Pai e filhos abrem em ordem de documento, que é a que o
    /// `StretchState` aceita.
    mutating func sync(_ state: inout StretchState, with target: Set<StretchID>) {
        let toClose = ids.subtracting(target)
        ids.subtract(toClose)
        for id in toClose where state.isOpen(id) { state.toggle(id) }
        for id in target.filter({ !state.isOpen($0) }).sorted() {
            if case .opened = state.toggle(id) { ids.insert(id) }
        }
    }

    /// Esquece o que abriu (o estado foi trocado por outro, com a memória da sessão).
    mutating func reset() {
        ids = []
    }
}
