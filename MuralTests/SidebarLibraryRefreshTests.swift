import Foundation
import MuralKit
import Testing

@testable import Mural

/// A releitura da biblioteca a cada volta ao app (`MuralsSidebar`) existe para o que OUTRO processo gravou na pasta: o que o
/// próprio app grava avisa pela revisão da biblioteca, e a revisão não vê o que veio de fora.
@Suite("Releitura da barra ao voltar ao app")
@MainActor
struct SidebarLibraryRefreshTests {
    @Test("A volta ao app mostra o mural gravado por fora")
    func foregroundRefreshShowsBoardWrittenElsewhere() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralSidebarRefresh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        _ = try await library.createNamedBoard("A")
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        // Sem trocar a política de ativação do processo de teste.
        tabs.dockPresence = { _ in }

        await tabs.sidebarLibrary.refresh(revision: tabs.libraryRevision, tabs: tabs)
        // A lista traz também uma entrada que não é mural salvo (a da biblioteca): conta-se a partir da leitura inicial.
        let initial = tabs.sidebarLibrary.entries.count
        #expect(initial >= 1)

        // Como outro processo: grava direto na biblioteca, sem passar pelo `tabs` (a revisão não muda).
        _ = try await library.createNamedBoard("B")
        let read = await tabs.sidebarLibrary.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs)
        #expect(!read)
        #expect(tabs.sidebarLibrary.entries.count == initial)

        // É o que a volta ao app chama.
        await tabs.sidebarLibrary.refresh(revision: tabs.libraryRevision, tabs: tabs)
        #expect(tabs.sidebarLibrary.entries.count == initial + 1)
    }
}
