import Foundation
import MuralKit

extension BoardWindowSession {
    private static var resizeActionName: String {
        String(localized: "Redimensionar Imagem", comment: "Nome da ação no menu Editar (Desfazer Redimensionar Imagem)")
    }

    /// Muda a largura de uma imagem da nota aberta na leitura, com uma entrada de desfazer ("Redimensionar Imagem").
    /// Recusa em mural só para ver, com a nota em edição (o rascunho é a fonte do texto) ou fora do mural.
    /// - Returns: `true` se o texto mudou.
    @discardableResult
    func resizeNoteImage(_ itemID: UUID, source: String, toPercent percent: Int) -> Bool {
        guard canEdit, let model, editingItemID != itemID, noteDrafts[itemID] == nil,
            let before = model.item(id: itemID)?.text,
            model.resizeNoteImage(itemID, source: source, toPercent: percent),
            let after = model.item(id: itemID)?.text
        else { return false }
        carryOpenStretches(of: itemID, from: before, to: after)
        registerNoteTextUndo(
            itemID,
            restoring: before,
            replacing: after,
            actionName: Self.resizeActionName
        ) { isRedoing in
            let actionName = Self.resizeActionName
            return isRedoing
                ? String(
                    localized: "Nada para refazer em “\(actionName)”: o texto da nota mudou depois do tamanho.",
                    comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                : String(
                    localized: "Nada para desfazer em “\(actionName)”: o texto da nota mudou depois do tamanho.",
                    comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
        }
        captureBoardIfNeeded()
        return true
    }

    /// Registra o desfazer e refazer de uma alteração pontual na leitura da nota (tamanho de imagem ou tarefa),
    /// trocando o texto só se ele continua como a ação o deixou e transferindo os parágrafos abertos nos dois sentidos.
    func registerNoteTextUndo(
        _ itemID: UUID,
        restoring target: String,
        replacing current: String,
        actionName: String,
        changedMessage: @escaping @MainActor (Bool) -> String
    ) {
        guard let undoManager, !isClosed, !isClosing else { return }
        undoManager.registerUndo(withTarget: self) { [self] _ in
            guard !isClosed else { return }
            revealForUndo?()
            // Pela sessão (referência fraca): o `undoManager` preso no fecho faria um ciclo enquanto a entrada vive.
            let isRedoing = self.undoManager?.isRedoing == true
            // Com a nota em edição ou com rascunho, o rascunho é a fonte do texto e gravaria por cima do desfazer.
            guard editingItemID != itemID, noteDrafts[itemID] == nil else {
                model?.lastError =
                    isRedoing
                    ? String(
                        localized: "Nada para refazer em “\(actionName)”: a nota está em edição. Termine a edição primeiro.",
                        comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                    : String(
                        localized: "Nada para desfazer em “\(actionName)”: a nota está em edição. Termine a edição primeiro.",
                        comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
                return
            }
            guard let model else { return }
            guard model.replaceNoteText(itemID, from: current, to: target) else {
                // Só o mural para ver já avisou pelo próprio `replaceNoteText`.
                if !model.isReadOnly {
                    model.lastError = changedMessage(isRedoing)
                }
                return
            }
            carryOpenStretches(of: itemID, from: current, to: target)
            registerNoteTextUndo(
                itemID,
                restoring: current,
                replacing: target,
                actionName: actionName,
                changedMessage: changedMessage
            )
            captureBoardIfNeeded()
        }
        undoManager.setActionName(actionName)
    }
}
