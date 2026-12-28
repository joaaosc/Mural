import Foundation

extension BoardModel {
    /// Põe no mural um cartão de função.
    /// - Returns: o cartão criado; `nil` num mural só para ver ou com conteúdo fora dos limites.
    @discardableResult
    public func addPlot(_ plot: PlotSnapshot, title: String, into parentID: UUID? = nil, at anchor: BoardPoint? = nil) -> BoardItem? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard plot.isValid else { return nil }
        let created = insertBatch([BoardItem(kind: .plot, title: title, parentID: parentID, plot: plot)], anchor: anchor).first
        if created != nil { persist() }
        return created
    }

    /// Muda as funções, os controles ou a janela de um cartão de função.
    /// - Returns: `false`, sem gravar, se o cartão não é de função, nada mudou ou o conteúdo passa dos limites.
    @discardableResult
    public func setPlot(_ plot: PlotSnapshot, for itemID: UUID) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .plot, item.plot != plot, plot.isValid else { return false }
        item.plot = plot
        board.update(item)
        persist()
        return true
    }
}
