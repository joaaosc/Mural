import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// Visualizar › Destacar: as ações de filtro que o menu chama passam pelo mesmo caminho da barra flutuante (a sessão).
@Suite("Filtros pelo menu")
@MainActor
struct BoardFilterMenuTests {
    /// Uma sessão com o mural pronto (restauração concluída), como a que o menu enxerga ao focar a janela.
    private func readySession(in directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Filtros"), registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        return session
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralFilterMenu-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test("Marcar, desmarcar e trocar o filtro de tipo")
    func typeFilter() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await readySession(in: directory)
        let actions = session.actions

        #expect(actions.canFilter)
        #expect(actions.filter == nil)
        actions.toggleFilter(.notes)
        #expect(actions.filter == .notes && session.filter == .notes, "marcou")
        actions.toggleFilter(.folders)
        #expect(actions.filter == .folders, "escolher outro troca")
        actions.toggleFilter(.folders)
        #expect(actions.filter == nil, "escolher o marcado desmarca")
        await session.handleWindowWillClose()
    }

    @Test("Marcar, desmarcar, trocar e limpar a cor; o tipo e a cor não se atrapalham")
    func colorFilter() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await readySession(in: directory)
        let actions = session.actions

        actions.toggleColorFilter(.red)
        #expect(actions.colorFilter == .red && session.colorFilter == .red)
        actions.toggleColorFilter(.blue)
        #expect(actions.colorFilter == .blue, "escolher outra cor troca")
        actions.toggleFilter(.tasks)
        #expect(actions.colorFilter == .blue && actions.filter == .tasks, "os dois valem juntos")
        actions.toggleColorFilter(.blue)
        #expect(actions.colorFilter == nil, "escolher a cor marcada desmarca")
        actions.toggleColorFilter(.green)
        actions.toggleColorFilter(nil)
        #expect(actions.colorFilter == nil, "Todas as Cores limpa")
        #expect(actions.filter == .tasks, "limpar a cor não mexe no tipo")
        await session.handleWindowWillClose()
    }

    @Test("Dentro de uma pasta os filtros do nível valem, e entrar nela começa sem destaque")
    func insideFolder() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await readySession(in: directory)
        let actions = session.actions
        let folderID = try #require(session.createFolder(named: "Pasta"))
        // Criar a pasta já entra nela: volta ao mural para começar do primeiro nível.
        session.setNavigation(path: [], filter: nil)

        #expect(actions.availableFilters == BoardFilter.allCases)
        actions.toggleFilter(.notes)
        actions.toggleColorFilter(.red)
        session.setNavigation(path: [.collection(folderID)], filter: nil)
        #expect(actions.canFilter)
        #expect(actions.availableFilters == [.folders, .notes, .tasks])
        #expect(actions.filter == nil && actions.colorFilter == nil, "cada nível começa sem destaque")
        actions.toggleFilter(.folders)
        #expect(actions.filter == .folders)
        await session.handleWindowWillClose()
    }

    @Test("Sem sessão, as ações ficam desabilitadas e não fazem nada")
    func withoutSession() {
        let actions = FocusedBoardActions()
        #expect(!actions.canFilter)
        #expect(actions.availableFilters.isEmpty)
        actions.toggleFilter(.notes)
        actions.toggleColorFilter(.red)
        #expect(actions.filter == nil && actions.colorFilter == nil)
    }
}
