import Foundation
import Observation

/// Entradas saíram do desfazer sem desfazer nem refazer (uma aba fechou e levou as dela). O `UndoManager` não avisa quando
/// `removeAllActions(withTarget:)` tira entradas; quem tira posta esta mensagem para o estado da barra não ficar velho.
struct UndoHistoryDidChangeMessage: NotificationCenter.MainActorMessage {
    typealias Subject = UndoManager
}

/// O desfazer e o refazer de uma janela, observáveis, para a barra mostrar os botões ativos e o nome da ação ("Desfazer Mover").
///
/// Acompanha o `UndoManager` pelas mensagens que ele manda ao abrir e fechar grupos, ao desfazer e ao refazer, e pela
/// `UndoHistoryDidChangeMessage` quando uma aba fecha. Não guarda o `UndoManager`: ele é da janela.
@MainActor
@Observable
final class UndoState {
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// O nome da ação que desfazer desfaria, como o menu Editar mostra depois de "Desfazer"; vazio sem nome ou sem ação.
    private(set) var undoActionName = ""
    /// O nome da ação que refazer refaria; vazio sem nome ou sem ação.
    private(set) var redoActionName = ""

    @ObservationIgnored private(set) weak var undoManager: UndoManager?
    @ObservationIgnored private var observations: [NotificationCenter.ObservationToken] = []

    init(undoManager: UndoManager? = nil) {
        attach(undoManager)
    }

    /// Passa a acompanhar este `UndoManager` (o da janela, que pode chegar depois da primeira vez que a barra aparece).
    func attach(_ undoManager: UndoManager?) {
        for observation in observations {
            NotificationCenter.default.removeObserver(observation)
        }
        observations = []
        self.undoManager = undoManager
        if let undoManager {
            observations = [
                observe(UndoManager.CheckpointMessage.self, of: undoManager),
                observe(UndoManager.DidOpenUndoGroupMessage.self, of: undoManager),
                observe(UndoManager.DidCloseUndoGroupMessage.self, of: undoManager),
                observe(UndoManager.DidUndoChangeMessage.self, of: undoManager),
                observe(UndoManager.DidRedoChangeMessage.self, of: undoManager),
                observe(UndoHistoryDidChangeMessage.self, of: undoManager),
            ]
        }
        refresh()
    }

    func undo() {
        guard let undoManager, undoManager.canUndo else { return refresh() }
        undoManager.undo()
        refresh()
    }

    func redo() {
        guard let undoManager, undoManager.canRedo else { return refresh() }
        undoManager.redo()
        refresh()
    }

    /// Lê de novo o estado do `UndoManager`; só troca o que mudou, para a barra não redesenhar à toa.
    func refresh() {
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false
        let undoName = canUndo ? undoManager?.undoActionName ?? "" : ""
        let redoName = canRedo ? undoManager?.redoActionName ?? "" : ""
        if self.canUndo != canUndo { self.canUndo = canUndo }
        if self.canRedo != canRedo { self.canRedo = canRedo }
        if undoActionName != undoName { undoActionName = undoName }
        if redoActionName != redoName { redoActionName = redoName }
    }

    private func observe<Message: NotificationCenter.MainActorMessage>(
        _ message: Message.Type, of undoManager: UndoManager
    ) -> NotificationCenter.ObservationToken where Message.Subject == UndoManager {
        NotificationCenter.default.addObserver(of: undoManager, for: message) { [weak self] _ in
            self?.refresh()
        }
    }
}
