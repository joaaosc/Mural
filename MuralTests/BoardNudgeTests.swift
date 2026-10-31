import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Mover sem arrastar")
@MainActor
struct BoardNudgeTests {
    @Test("Cada direção desloca só o seu eixo, no sentido certo")
    func offsets() {
        #expect(NudgeDirection.left.offset(step: 40) == CGSize(width: -40, height: 0))
        #expect(NudgeDirection.right.offset(step: 40) == CGSize(width: 40, height: 0))
        #expect(NudgeDirection.up.offset(step: 10) == CGSize(width: 0, height: -10))
        #expect(NudgeDirection.down.offset(step: 10) == CGSize(width: 0, height: 10))
        #expect(NudgeDirection(.up) == .up)
        #expect(Set(NudgeDirection.allCases.map(\.title)).count == 4)
    }

    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Setas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        return session
    }

    @Test("A marcação anda junto, e sem marcação ou sem permissão nada se move")
    func nudgeSelection() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNudge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let first = try #require(model.importText("Primeiro", as: .text))
        let second = try #require(model.importText("Segundo", as: .sticky))
        let delta = CGSize(width: 10, height: -10)

        #expect(session.nudgeSelection(by: delta) == false, "sem marcação não faz nada")
        #expect(model.item(id: first.id)?.position == first.position)

        session.select([first.id, second.id])
        #expect(session.nudgeSelection(by: delta))
        #expect(model.item(id: first.id)?.position == BoardPoint(x: first.position.x + 10, y: first.position.y - 10))
        #expect(model.item(id: second.id)?.position == BoardPoint(x: second.position.x + 10, y: second.position.y - 10))

        model.isReadOnly = true
        #expect(session.nudgeSelection(by: delta) == false, "somente leitura recusa")
    }
}
