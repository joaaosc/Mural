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
        registerNoteTextUndo(itemID, restoring: before, replacing: after)
        captureBoardIfNeeded()
        return true
    }

    /// O desfazer da imagem troca só o texto da nota, e só se ele continua como a ação o deixou: uma edição feita depois
    /// vale mais que a entrada. O refazer nasce aqui mesmo, ao desfazer.
    private func registerNoteTextUndo(_ itemID: UUID, restoring target: String, replacing current: String) {
        guard let undoManager, !isClosed else { return }
        undoManager.registerUndo(withTarget: self) { session in
            guard !session.isClosed else { return }
            session.revealForUndo?()
            // Pela sessão (referência fraca): o `undoManager` preso no fecho faria um ciclo enquanto a entrada vive.
            let isRedoing = session.undoManager?.isRedoing == true
            let actionName = Self.resizeActionName
            // Com a nota em edição ou com rascunho, o rascunho é a fonte do texto e gravaria por cima do desfazer.
            guard session.editingItemID != itemID, session.noteDrafts[itemID] == nil else {
                session.model?.lastError =
                    isRedoing
                    ? String(
                        localized: "Nada para refazer em “\(actionName)”: a nota está em edição. Termine a edição primeiro.",
                        comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                    : String(
                        localized: "Nada para desfazer em “\(actionName)”: a nota está em edição. Termine a edição primeiro.",
                        comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
                return
            }
            guard let model = session.model else { return }
            guard model.replaceNoteText(itemID, from: current, to: target) else {
                // Só o mural para ver já avisou pelo próprio `replaceNoteText`.
                if !model.isReadOnly {
                    model.lastError =
                        isRedoing
                        ? String(
                            localized: "Nada para refazer em “\(actionName)”: o texto da nota mudou depois do tamanho.",
                            comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                        : String(
                            localized: "Nada para desfazer em “\(actionName)”: o texto da nota mudou depois do tamanho.",
                            comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
                }
                return
            }
            session.carryOpenStretches(of: itemID, from: current, to: target)
            session.registerNoteTextUndo(itemID, restoring: current, replacing: target)
            session.captureBoardIfNeeded()
        }
        undoManager.setActionName(Self.resizeActionName)
    }

    /// Os parágrafos abertos da página continuam abertos no texto novo, como em `toggleNoteTask`.
    private func carryOpenStretches(of itemID: UUID, from old: String, to new: String) {
        let open = openStretchIDs(for: itemID, source: old)
        if !open.isEmpty { recordOpenStretches(Set(open), for: itemID, source: new) }
    }
}
