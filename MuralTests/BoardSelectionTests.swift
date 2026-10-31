import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Seleção de cartões pelo teclado e pelos menus")
@MainActor
struct BoardSelectionTests {
    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Seleção")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        return session
    }

    private func withDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralSelection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    @Test("Selecionar tudo marca os cartões do mural; num mural vazio não marca nada")
    func selectAll() async throws {
        try await withDirectory { directory in
            let session = try await makeSession(directory)
            let model = try #require(session.model)
            session.selectAll()
            #expect(session.currentSelection.isEmpty)
            let first = try #require(model.importText("Primeiro", as: .text))
            let second = try #require(model.importText("Segundo", as: .sticky))
            session.selectAll()
            #expect(session.currentSelection == [first.id, second.id])
            #expect(session.isSelecting)
        }
    }

    @Test("Marcar Cartões mantém o seletor aberto sem cartões marcados; Cancelar o desliga")
    func markingMode() async throws {
        try await withDirectory { directory in
            let session = try await makeSession(directory)
            let model = try #require(session.model)
            let card = try #require(model.importText("Nota", as: .text))
            #expect(session.isSelecting == false)

            session.toggleMarkingMode()
            #expect(session.isMarkingMode)
            #expect(session.isSelecting, "aberto mesmo sem nada marcado")
            #expect(session.currentSelection.isEmpty)

            session.toggleSelection(card.id)
            session.clearSelection()
            #expect(session.isMarkingMode == false)
            #expect(session.isSelecting == false)

            session.toggleMarkingMode()
            session.toggleMarkingMode()
            #expect(session.isMarkingMode == false, "alternar de novo desliga")
        }
    }

    @Test("A aba que sai da frente desliga a marcação")
    func markingModeEndsWhenTabLeaves() async throws {
        try await withDirectory { directory in
            let session = try await makeSession(directory)
            session.toggleMarkingMode()
            session.suspendPresentation()
            #expect(session.isMarkingMode == false)
        }
    }
}
