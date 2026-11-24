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

    @Test("As setas levam a marcação para antes da origem e param no limite do mural, o mesmo do cartão sozinho")
    func nudgeStopsAtTheBoardLimit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNudge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let card = try #require(model.importText("Primeiro", as: .text))
        session.select([card.id])

        #expect(session.nudgeSelection(by: CGSize(width: -card.position.x - 300, height: -card.position.y - 200)))
        #expect(model.item(id: card.id)?.position == BoardPoint(x: -300, y: -200))
        #expect(session.nudgeSelection(by: CGSize(width: -9_000, height: -9_000)))
        #expect(model.item(id: card.id)?.position == BoardPoint(x: -1_638, y: -1_638))
        #expect(session.nudgeSelection(by: CGSize(width: -10, height: 0)) == true, "no limite, a seta não move, mas a tecla é dela")
        #expect(model.item(id: card.id)?.position == BoardPoint(x: -1_638, y: -1_638))
    }

    @Test("Com dois cartões marcados, as setas param o grupo inteiro no limite, sem deformá-lo")
    func nudgeKeepsGroupShapeAtTheLimit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNudge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let left = try #require(model.importText("Esquerda", as: .text))
        let right = try #require(model.importText("Direita", as: .text))
        model.arrange([left.id: BoardPoint(x: -1_600, y: 0), right.id: BoardPoint(x: -1_400, y: 0)])
        session.select([left.id, right.id])

        #expect(session.nudgeSelection(by: CGSize(width: -100, height: 0)))
        #expect(model.item(id: left.id)?.position == BoardPoint(x: -1_638, y: 0))
        #expect(model.item(id: right.id)?.position == BoardPoint(x: -1_438, y: 0))
    }
}
