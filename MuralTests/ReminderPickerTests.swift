import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Escolha de lembretes")
@MainActor
struct ReminderPickerTests {
    private func snap(_ id: String, _ title: String, done: Bool = false) -> ReminderSnapshot {
        ReminderSnapshot(identifier: id, title: title, isCompleted: done, listTitle: "Casa")
    }

    @Test("Lista vazia por busca, por concluídos ocultos ou de verdade")
    func emptyReasons() {
        let all = [snap("1", "A", done: true), snap("2", "B", done: true)]
        #expect(ReminderPickerFilter.emptyReason(all, query: "zzz", showCompleted: false) == .search)
        #expect(ReminderPickerFilter.emptyReason(all, query: "", showCompleted: false) == .completedHidden(2))
        #expect(ReminderPickerFilter.emptyReason(all, query: "", showCompleted: true) == .none)
        #expect(ReminderPickerFilter.emptyReason([], query: "", showCompleted: false) == .none)
    }

    @Test("Concluído entra no rótulo falado da linha")
    func spokenTitle() {
        #expect(ReminderPickerFilter.spokenTitle(snap("1", "A", done: true)) == "A, concluído")
        #expect(ReminderPickerFilter.spokenTitle(snap("2", "B")) == "B")
    }

    /// Conclui a restauração do mural, como faz a tela, para a sessão aceitar conteúdo.
    private func makeReady(_ session: BoardWindowSession) throws {
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
    }

    @Test("Esconde concluídos e põe os pendentes primeiro")
    func order() {
        let all = [snap("1", "A", done: true), snap("2", "B"), snap("3", "C", done: true), snap("4", "D")]
        let hidden = ReminderPickerFilter.visible(all, query: "", showCompleted: false)
        #expect(hidden.map(\.identifier) == ["2", "4"])
        let shown = ReminderPickerFilter.visible(all, query: "", showCompleted: true)
        #expect(shown.map(\.identifier) == ["2", "4", "1", "3"])
    }

    @Test("A busca ignora maiúsculas e acentos")
    func search() {
        let all = [snap("1", "Reunião de equipe"), snap("2", "Comprar pão")]
        #expect(ReminderPickerFilter.visible(all, query: "reuniao", showCompleted: true).map(\.identifier) == ["1"])
        #expect(ReminderPickerFilter.visible(all, query: "  PÃO ", showCompleted: true).map(\.identifier) == ["2"])
        #expect(ReminderPickerFilter.visible(all, query: "xyz", showCompleted: true).isEmpty)
    }

    @Test("Adicionar os escolhidos cria os cartões na pasta aberta")
    func addCreatesCards() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralPicker-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Lembretes")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        let fake = FakeReminders()
        session.reminders = fake
        await session.load()
        try makeReady(session)
        let model = try #require(session.model)
        let snapshots = ReminderPickerFilter.visible(
            try await fake.reminders(inList: "casa", includingCompleted: true), query: "", showCompleted: true)
        let ids = session.addReminders(snapshots)
        #expect(ids.count == snapshots.count)
        #expect(model.reminderItems.count == snapshots.count)
    }
}

@Suite("Leitura da folha de Lembretes")
@MainActor
struct ReminderPickerLoaderTests {
    private func makeLoader(_ fake: FakeReminders, list: String = "casa") async -> ReminderPickerLoader {
        let loader = ReminderPickerLoader(provider: fake)
        await loader.refreshLists()
        loader.selectedListID = list
        return loader
    }

    @Test("a leitura da lista antiga que termina depois da troca não grava sob a lista nova")
    func lateReadOfPreviousListIsDiscarded() async {
        let fake = FakeReminders()
        fake.readDelays["casa"] = .milliseconds(250)
        let loader = await makeLoader(fake)
        let slow = Task { await loader.load() }
        await Task.yield()
        loader.selectedListID = "trabalho"
        await loader.load()
        await slow.value
        #expect(loader.loadedListID == "trabalho")
        #expect(loader.loaded.map(\.identifier) == ["trab-1", "trab-2"])
    }

    @Test("duas releituras da mesma lista terminando fora de ordem: vale a mais nova")
    func outOfOrderReloads() async {
        let fake = FakeReminders()
        fake.readDelays["casa"] = .milliseconds(250)
        let loader = await makeLoader(fake)
        let old = Task { await loader.load() }
        // A leitura lenta já viu os dois lembretes; a rápida vê só um.
        await Task.yield()
        fake.remove(identifier: "casa-2")
        fake.readDelays["casa"] = nil
        await loader.load()
        await old.value
        #expect(loader.loaded.map(\.identifier) == ["casa-1"])
    }

    @Test("marcado que sumiu da lista relida sai da marcação; marcado de outra lista fica")
    func chosenIsPruned() async {
        let fake = FakeReminders()
        let loader = await makeLoader(fake)
        await loader.load()
        loader.chosen = loader.loaded
        loader.chosen.append(ReminderSnapshot(identifier: "trab-1", title: "Enviar relatório", listTitle: "Trabalho"))
        fake.remove(identifier: "casa-2")
        await loader.load()
        #expect(loader.chosen.map(\.identifier) == ["casa-1", "trab-1"])
    }

    @Test("falha com a lista cheia mantém a lista e avisa; trocar de lista com falha não deixa a outra lista")
    func failureKeepsOrClears() async {
        let fake = FakeReminders()
        let loader = await makeLoader(fake)
        await loader.load()
        fake.failsToRead = true
        await loader.load()
        #expect(loader.loadFailed)
        #expect(loader.loaded.count == 2)
        loader.selectedListID = "trabalho"
        await loader.load()
        #expect(loader.loadFailed)
        #expect(loader.loaded.isEmpty)
    }

    @Test("perder o acesso zera o aviso de falha")
    func resetClearsFailure() async {
        let fake = FakeReminders()
        fake.failsToRead = true
        let loader = await makeLoader(fake)
        await loader.load()
        #expect(loader.loadFailed)
        loader.reset()
        #expect(!loader.loadFailed)
        #expect(loader.loaded.isEmpty)
    }
}
