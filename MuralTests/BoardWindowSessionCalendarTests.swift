import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Eventos do Calendário na sessão")
@MainActor
struct BoardWindowSessionCalendarTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralCalendar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeSession(directory: URL) async throws -> (BoardWindowSession, FakeCalendar) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Calendário")
        let registry = BoardSessionRegistry(library: library)
        let session = BoardWindowSession(route: route, registry: registry)
        let fake = FakeCalendar()
        session.calendar = fake
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero, containerSize: metrics.containerSize,
            contentSize: metrics.contentSize, contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
        return (session, fake)
    }

    @Test("Adicionar cria um cartão por evento, com título e estado")
    func add() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        let item = try #require(model.item(id: id))
        #expect(item.kind == .appLink)
        #expect(item.title == first.title)
        #expect(item.appLink?.app == .calendar)
        #expect(item.appLink?.event == first.info)
    }

    @Test("Evento que sumiu fica marcado como apagado")
    func missing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.markMissing(identifier: first.info.identifier)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event?.isMissing == true)
    }

    @Test("Mudou de hora no Calendário: o cartão grava a nova")
    func changed() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        var moved = first.info
        moved.start = moved.start.addingTimeInterval(3_600)
        moved.end = moved.end.addingTimeInterval(3_600)
        fake.replace(moved)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event == moved)
        #expect(model.item(id: id)?.title == first.title)
    }

    @Test("Sem acesso, o cartão fica como está")
    func unavailable() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.markMissing(identifier: first.info.identifier)
        fake.access = .denied
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event == first.info)
    }
}
