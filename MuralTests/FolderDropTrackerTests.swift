import Foundation
import Testing

@testable import Mural

/// Qual pasta receberia o cartão arrastado se ele fosse solto agora.
@MainActor
struct FolderDropTrackerTests {
    private let first = UUID()
    private let second = UUID()

    @Test("Começando dentro de uma pasta, soltar nela sem o ponteiro ter saído não guarda")
    func startFolderIsNotATargetUntilThePointerLeaves() {
        var tracker = FolderDropTracker(startFolder: first)
        #expect(tracker.target == nil)

        tracker.update(folderUnderPointer: first)
        tracker.update(folderUnderPointer: first)
        #expect(tracker.target == nil)
        #expect(tracker.startFolder == first, "o ponteiro ainda não saiu da pasta inicial")
    }

    @Test("Depois de sair da pasta inicial, voltar a ela a torna destino na hora")
    func returningToStartFolderMakesItTheTarget() {
        var tracker = FolderDropTracker(startFolder: first)
        tracker.update(folderUnderPointer: nil)
        #expect(tracker.target == nil)

        tracker.update(folderUnderPointer: first)
        #expect(tracker.target == first)
    }

    @Test("Entrar numa pasta a torna destino na hora, sem espera")
    func enteringAFolderMakesItTheTargetRightAway() {
        var tracker = FolderDropTracker(startFolder: nil)
        tracker.update(folderUnderPointer: nil)
        #expect(tracker.target == nil)

        tracker.update(folderUnderPointer: first)
        #expect(tracker.target == first)
    }

    @Test("Da pasta inicial direto para outra pasta, a outra vira destino")
    func goingStraightToAnotherFolderMakesItTheTarget() {
        var tracker = FolderDropTracker(startFolder: first)
        tracker.update(folderUnderPointer: second)
        #expect(tracker.target == second)
        #expect(tracker.startFolder == nil)
    }

    @Test("Sair do destino zera o destino; trocar de pasta troca o destino")
    func leavingOrSwitchingUpdatesTheTarget() {
        var tracker = FolderDropTracker(startFolder: nil)
        tracker.update(folderUnderPointer: first)
        tracker.update(folderUnderPointer: second)
        #expect(tracker.target == second)

        tracker.update(folderUnderPointer: nil)
        #expect(tracker.target == nil)
    }
}
