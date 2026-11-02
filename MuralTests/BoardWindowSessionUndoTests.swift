import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Desfazer e refazer na sessão do mural")
@MainActor
struct BoardWindowSessionUndoTests {
    /// Um mural pronto, com o desfazer de uma janela de mentira e alguns cartões de cada tipo.
    private struct Fixture {
        let directory: URL
        let route: BoardRoute
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let note: BoardItem
        let sticky: BoardItem
        let folder: BoardItem
        let inner: BoardItem
        let freeText: BoardFreeText
    }

    private func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralUndo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Desfazer")
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), usesOnDeviceModel: false)
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.restoreTarget ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target, containerSize: metrics.containerSize, contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
        let model = try #require(session.model)
        let note = try #require(model.importText("Nota", as: .text))
        let sticky = model.createSticky()
        let folder = model.createFolder(named: "Pasta")
        let inner = model.createSticky(into: folder.id)
        let freeText = model.createFreeText("Livre")
        session.captureBoardIfNeeded()
        let undo = UndoManager()
        // Cada ação do teste é um grupo, como um evento da interface.
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(
            directory: directory, route: route, session: session, model: model, undo: undo, note: note, sticky: sticky,
            folder: folder, inner: inner, freeText: freeText)
    }

    /// Faz a ação num grupo de desfazer, desfaz (o mural volta a ser o de antes, por inteiro) e refaz (volta a ser o de depois).
    private func expectRoundTrip(
        _ fixture: Fixture, named name: String, sourceLocation: SourceLocation = #_sourceLocation, _ action: () -> Void
    ) {
        let before = fixture.model.board
        fixture.undo.beginUndoGrouping()
        action()
        fixture.undo.endUndoGrouping()
        let after = fixture.model.board
        #expect(after != before, "a ação mudou o mural", sourceLocation: sourceLocation)
        #expect(fixture.undo.canUndo, sourceLocation: sourceLocation)
        #expect(fixture.undo.undoActionName == name, sourceLocation: sourceLocation)

        fixture.undo.undo()
        #expect(fixture.model.board == before, "desfazer devolve o mural de antes", sourceLocation: sourceLocation)
        #expect(fixture.undo.redoActionName == name, sourceLocation: sourceLocation)

        fixture.undo.redo()
        #expect(fixture.model.board == after, "refazer devolve o mural de depois", sourceLocation: sourceLocation)
        #expect(fixture.undo.undoActionName == name, sourceLocation: sourceLocation)
    }

    @Test("Mover um cartão volta a posição e o lugar na lista")
    func moveOne() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let order = fixture.model.board.items.map(\.id)
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        }
        fixture.undo.undo()
        #expect(fixture.model.board.items.map(\.id) == order, "o cartão movido volta a ficar embaixo de quem estava por cima")
    }

    @Test("Mover em grupo, pelas setas ou pelo arrasto, desfaz o grupo inteiro de uma vez")
    func moveGroupAndNudge() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.select([fixture.note.id, fixture.sticky.id])
        expectRoundTrip(fixture, named: "Mover") {
            #expect(fixture.session.nudgeSelection(by: CGSize(width: 10, height: 0)))
        }
        let origins = [fixture.note.id: fixture.note.position, fixture.sticky.id: fixture.sticky.position]
        let current = origins.mapValues { BoardPoint(x: $0.x + 10, y: $0.y) }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.moveGroup(from: current, to: current.mapValues { BoardPoint(x: $0.x + 300, y: $0.y + 200) })
        }
    }

    @Test("Redimensionar cartão e texto livre volta o tamanho (e a posição, ao puxar outro canto)")
    func resize() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resize(fixture.sticky.id, to: BoardSize(width: 300, height: 200))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resize(fixture.sticky.id, to: BoardSize(width: 400, height: 220), at: BoardPoint(x: 40, y: 40))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resizeFreeText(fixture.freeText.id, to: BoardSize(width: 320, height: 240))
        }
        expectRoundTrip(fixture, named: "Mudar Tamanho") {
            fixture.session.resizeFreeText(
                fixture.freeText.id, to: BoardSize(width: 300, height: 260), at: BoardPoint(x: 50, y: 60))
        }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.moveFreeText(fixture.freeText.id, to: BoardPoint(x: 1_200, y: 900))
        }
    }

    @Test("Cor de um cartão e da seleção voltam à de antes")
    func color() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Mudar Cor") {
            fixture.session.setColorTag(.red, for: fixture.note.id)
        }
        fixture.session.select([fixture.note.id, fixture.sticky.id])
        expectRoundTrip(fixture, named: "Mudar Cor") {
            fixture.session.colorSelection(.blue)
        }
        expectRoundTrip(fixture, named: "Remover Cor") {
            fixture.session.colorSelection(nil)
        }
    }

    @Test("Guardar na pasta, tirar dela e soltar dentro dela voltam a pasta e o lugar")
    func folders() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        // Cada volta termina refeita: a seguinte parte do estado que a anterior deixou.
        expectRoundTrip(fixture, named: "Mover para a Pasta") {
            fixture.session.moveIntoFolder(fixture.note.id, folderID: fixture.folder.id)
        }
        expectRoundTrip(fixture, named: "Mover") {
            fixture.session.placeInFolder(fixture.inner.id, at: BoardPoint(x: 80, y: 120))
        }
        expectRoundTrip(fixture, named: "Mover para o Mural") {
            fixture.session.moveUp(fixture.note.id)
        }
        expectRoundTrip(fixture, named: "Mover para o Mural") {
            fixture.session.moveToBoard(fixture.inner.id)
        }
        let origins = [fixture.sticky.id: fixture.sticky.position]
        expectRoundTrip(fixture, named: "Mover para a Pasta") {
            fixture.session.moveGroupIntoFolder(from: origins, folderID: fixture.folder.id)
        }
    }

    @Test("Renomear pasta e cartão e editar a legenda voltam o texto de antes")
    func names() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        expectRoundTrip(fixture, named: "Renomear") {
            fixture.session.renameFolder(fixture.folder.id, to: "Arquivo")
        }
        expectRoundTrip(fixture, named: "Renomear") {
            fixture.session.renameItem(fixture.note.id, to: "Lembrete")
        }
        expectRoundTrip(fixture, named: "Editar Legenda") {
            fixture.session.setCaption("Uma legenda", for: fixture.note.id)
        }
        fixture.undo.undo()
        #expect(fixture.session.captionDraft(for: fixture.note.id).isEmpty, "o rascunho não devolve a legenda desfeita")
        fixture.session.commitCaptionDrafts()
        #expect(fixture.model.item(id: fixture.note.id)?.caption == nil)
    }

    @Test("Desfazer o que veio depois volta só o que ainda está como a ação deixou")
    func laterChangesSurvive() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.undo.beginUndoGrouping()
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.undo.endUndoGrouping()
        // Como uma mudança chegada do iCloud: muda a cor da nota, sem passar pelo desfazer.
        _ = fixture.model.setColorTag(.green, for: fixture.note.id)

        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.note.id)?.position == fixture.note.position)
        #expect(fixture.model.item(id: fixture.note.id)?.colorTag == .green)
    }

    @Test("Desfazer uma entrada de outra aba traz a aba dela para a frente")
    func revealsOwnerTab() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var revealed = 0
        fixture.session.revealForUndo = { revealed += 1 }
        fixture.undo.beginUndoGrouping()
        fixture.session.setColorTag(.red, for: fixture.note.id)
        fixture.undo.endUndoGrouping()
        fixture.undo.undo()
        #expect(revealed == 1)
    }

    @Test("Fechar a sessão tira as entradas dela do desfazer da janela")
    func closingEndsHistory() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.undo.beginUndoGrouping()
        fixture.session.move(fixture.note.id, to: BoardPoint(x: 2_000, y: 1_500))
        fixture.undo.endUndoGrouping()
        #expect(fixture.undo.canUndo)

        await fixture.session.handleWindowWillClose()
        #expect(fixture.session.isClosed)
        #expect(!fixture.undo.canUndo)
        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.note.id)?.position == BoardPoint(x: 2_000, y: 1_500))
    }
}
