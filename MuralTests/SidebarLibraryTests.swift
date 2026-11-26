import Foundation
import MuralKit
import Testing

@testable import Mural

/// A lista da barra lateral vive em `MuralTabs`: esconder e mostrar a barra não relê a biblioteca.
@Suite("Lista da barra lateral")
@MainActor
struct SidebarLibraryTests {
    private func makeLibrary() throws -> (BoardLibrary, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralSidebar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (BoardLibrary(rootDirectory: directory), directory)
    }

    @Test("Só relê quando a biblioteca mudou; a lista guardada continua à mostra enquanto isso")
    func readsAgainOnlyWhenTheLibraryRevisionChanges() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        _ = try await library.createNamedBoard("A")
        let sidebar = tabs.sidebarLibrary
        #expect(!sidebar.isLoaded)

        #expect(await sidebar.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs), "a primeira leitura sempre acontece")
        #expect(sidebar.isLoaded)
        let count = sidebar.entries.count
        #expect(sidebar.entries.contains { $0.manifest.name == "A" })

        // A barra some e volta sem a biblioteca ter mudado (`libraryRevision` igual): nada de reler.
        _ = try await library.createNamedBoard("B")
        #expect(!(await sidebar.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs)))
        #expect(sidebar.entries.count == count, "a lista guardada não foi relida")

        // Uma mudança avisada (`libraryDidChange`) pede a leitura na próxima vez que a barra aparecer.
        tabs.libraryDidChange()
        #expect(await sidebar.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs))
        #expect(sidebar.entries.count == count + 1)
        #expect(sidebar.readRevision == tabs.libraryRevision)
    }

    @Test("Relê mesmo com a mesma revisão quando a leitura é pedida (app ativo, tentar novamente)")
    func forcedRefreshIgnoresTheRevision() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        _ = try await library.createNamedBoard("A")
        let sidebar = tabs.sidebarLibrary
        await sidebar.refresh(revision: tabs.libraryRevision, tabs: tabs)
        let count = sidebar.entries.count

        _ = try await library.createNamedBoard("B")
        await sidebar.refresh(revision: tabs.libraryRevision, tabs: tabs)
        #expect(sidebar.entries.count == count + 1)
    }

    @Test("O aviso de ilegíveis não chama o arquivo de estado da biblioteca de mural")
    func unreadableNoticeDoesNotCallTheLibraryStateABoard() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await library.createNamedBoard("A")
        try Data("{".utf8).write(to: directory.appendingPathComponent("LibraryState.json"))
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let sidebar = tabs.sidebarLibrary
        await sidebar.refresh(revision: tabs.libraryRevision, tabs: tabs)

        #expect(sidebar.unreadable.map(\.packageName) == ["LibraryState.json"])
        #expect(UnreadableNotice.title(for: sidebar.unreadable) == "Os dados da biblioteca não puderam ser lidos")

        let board = BoardLibraryIssue(packageName: "x.mural", reason: "r")
        let other = BoardLibraryIssue(packageName: "y.mural", reason: "r")
        let state = BoardLibraryIssue(packageName: "LibraryState.json", reason: "r")
        #expect(UnreadableNotice.title(for: [board]) == "1 mural não pôde ser lido")
        #expect(UnreadableNotice.title(for: [board, other]) == "2 murais não puderam ser lidos")
        #expect(UnreadableNotice.title(for: [board, state]) == "1 mural e os dados da biblioteca não puderam ser lidos")
    }
}
