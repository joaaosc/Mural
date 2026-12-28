import Foundation
import MuralKit

/// O que as páginas de tabela e de função têm na tela e ainda não gravaram.
extension BoardWindowSession {
    var hasPageDrafts: Bool { cellDraft != nil || plotDraft != nil }

    /// Também ao sair do app, trocar de mural ou fechar a janela com o cursor ainda no campo.
    func commitPageDrafts() {
        commitCellDraft()
        commitPlotDraft()
    }

    func setPlotDraft(_ plot: PlotSnapshot?, for itemID: UUID) {
        plotDraft = canEdit && NumberKitAccess.isUnlocked ? plot.map { (itemID, $0) } : nil
    }

    /// Uma entrada de desfazer por gesto: arrastar um controle grava ao soltar, e não a cada passo.
    private func commitPlotDraft() {
        guard let (itemID, plot) = plotDraft else { return }
        plotDraft = nil
        guard !isClosed, canEdit,
            recordUndo("Editar Função", items: [itemID], { model?.setPlot(plot, for: itemID) == true })
        else { return }
        captureBoardIfNeeded()
    }
}
