import Foundation
import Testing

@testable import Mural

@Suite("Estado de desfazer e refazer da barra")
@MainActor
struct UndoStateTests {
    /// Um contador que se desfaz e se refaz, registrando o caminho de volta como a sessão do mural.
    @MainActor
    private final class Counter {
        var value = 0

        func add(_ amount: Int, undoManager: UndoManager, named name: String) {
            value += amount
            undoManager.registerUndo(withTarget: self) { counter in
                counter.add(-amount, undoManager: undoManager, named: name)
            }
            undoManager.setActionName(name)
        }
    }

    @Test("Segue o UndoManager: botões ativos e nomes das ações ao fazer, desfazer e refazer")
    func followsUndoManager() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let state = UndoState(undoManager: undoManager)
        let counter = Counter()
        #expect(!state.canUndo && !state.canRedo)
        #expect(state.undoActionName.isEmpty && state.redoActionName.isEmpty)

        undoManager.beginUndoGrouping()
        counter.add(1, undoManager: undoManager, named: "Mover")
        undoManager.endUndoGrouping()
        #expect(state.canUndo)
        #expect(state.undoActionName == "Mover")
        #expect(!state.canRedo)

        state.undo()
        #expect(counter.value == 0)
        #expect(!state.canUndo)
        #expect(state.canRedo)
        #expect(state.redoActionName == "Mover")

        state.redo()
        #expect(counter.value == 1)
        #expect(state.canUndo && !state.canRedo)

        // Desfeito pelo menu Editar, sem passar pelo estado: as mensagens do UndoManager o atualizam.
        undoManager.undo()
        #expect(!state.canUndo && state.canRedo)
    }

    @Test("Com grupos por evento, a ação aparece assim que é registrada")
    func groupsByEvent() {
        let undoManager = UndoManager()
        let state = UndoState(undoManager: undoManager)
        let counter = Counter()
        counter.add(1, undoManager: undoManager, named: "Apagar Cartão")
        #expect(state.canUndo)
        state.undo()
        #expect(counter.value == 0)
        #expect(state.redoActionName == "Apagar Cartão")
    }

    @Test("Entradas tiradas ao fechar uma aba desligam os botões; sem UndoManager, nada fica ativo")
    func removedActions() {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        let state = UndoState(undoManager: undoManager)
        let counter = Counter()
        undoManager.beginUndoGrouping()
        counter.add(1, undoManager: undoManager, named: "Mover")
        undoManager.endUndoGrouping()
        #expect(state.canUndo)

        undoManager.removeAllActions(withTarget: counter)
        NotificationCenter.default.post(UndoHistoryDidChangeMessage(), subject: undoManager)
        #expect(!state.canUndo)

        state.attach(nil)
        state.undo()
        #expect(!state.canUndo && !state.canRedo)
    }
}
