extension MuralTabs {
    /// ⌘F no mural: abre a busca da barra lateral já restrita ao mural da frente (ficha "Neste mural").
    func searchInSelectedBoard() {
        guard let boardID = selected?.boardID, let search else { return }
        search.scope(to: boardID)
        focusSearchField()
    }
}
