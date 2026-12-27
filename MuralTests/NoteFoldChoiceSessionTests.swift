import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// A escolha de dobrar os parágrafos de uma nota é do estado de visualização do mural: grava com ele, volta ao reabrir e some
/// com a nota.
@Suite("Escolha de dobra por nota, pela sessão")
@MainActor
struct NoteFoldChoiceSessionTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralNoteFold-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeReady(_ session: BoardWindowSession) async throws {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.zoom.scrollRequest?.point ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
    }

    /// Uma sessão pronta com uma nota de dois parágrafos de duas frases.
    private func makeSession(_ library: BoardLibrary, route: BoardRoute) async throws -> (BoardWindowSession, UUID) {
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let model = try #require(session.model)
        let id = model.createNote().id
        model.updateNote(id, title: "Nota", text: "Primeira frase. Segunda frase.\n\nTerceira frase. Quarta frase.")
        session.captureBoardIfNeeded()
        return (session, id)
    }

    @Test("Alternar a escolha da nota grava o valor explícito, e o mural reaberto o traz de volta")
    func choiceIsSavedAndReloaded() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Dobra")
        let (first, note) = try await makeSession(library, route: route)
        #expect(first.foldOverrides.isEmpty)

        first.setFoldsParagraphs(false, for: note)
        #expect(first.foldOverrides == [note: false])
        first.setFoldsParagraphs(true, for: note)
        #expect(first.foldOverrides == [note: true], "o valor explícito fica, mesmo igual ao padrão")
        first.setFoldsParagraphs(false, for: note)
        await first.handleWindowWillClose()

        let second = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await second.load()
        #expect(second.foldOverrides == [note: false])
        #expect(second.workspace.foldOverrides == [note: false])
        await second.handleWindowWillClose()
    }

    private struct NoteAndCard: View {
        let session: BoardWindowSession
        let model: BoardModel
        let note: BoardItem
        @Namespace private var namespace

        var body: some View {
            HStack(alignment: .top, spacing: 48) {
                CardButton(
                    item: note, model: model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false),
                    onOpen: { Issue.record("O controle do cartão abriu a nota") }, selection: CardSelection(session: session)
                )
                .frame(width: 240, height: 240)
                NotePageContent(item: note, model: model, session: session).frame(width: 350)
            }
            .padding(32)
            .environment(\.boardActions, session.actions)
            .environment(\.foldsNoteParagraphs, true)
        }
    }

    @Test("A seta e os controles do cartão e da página compartilham a mesma escolha")
    func hostedControls() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Leitura")
        let (session, id) = try await makeSession(library, route: route)
        let model = try #require(session.model)
        let note = try #require(model.item(id: id))
        let host = NSHostingView(rootView: NoteAndCard(session: session, model: model, note: note))
        let window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: 702, height: 304),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
        func element(_ id: String) -> NSObject? {
            var queue: [NSObject] = [host]
            while let node = queue.popLast() {
                let key = NSSelectorFromString("accessibilityIdentifier")
                if node.responds(to: key), node.perform(key)?.takeUnretainedValue() as? String == id { return node }
                let children = NSSelectorFromString("accessibilityChildren")
                if node.responds(to: children) { queue += node.perform(children)?.takeUnretainedValue() as? [NSObject] ?? [] }
            }
            return nil
        }
        func settle() async throws {
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        func press(_ id: String) async throws {
            let button = try #require(element(id), "Faltou o controle \(id)")
            _ = button.perform(NSSelectorFromString("accessibilityPerformPress"))
            try await settle()
        }
        try await settle()
        try await press("stretch-0")
        let memory = try #require(session.workspace.openStretches[id])
        #expect(memory.closedIDs?.count == 1)
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "nota-cartao.png")
        try await press("card-fold-toggle")
        #expect(session.foldOverrides == [id: false])
        #expect(element("stretch-0") == nil)
        try await press("note-fold-toggle")
        #expect(session.foldOverrides == [id: true])
        #expect(session.workspace.openStretches[id] == memory)
        try await press("stretch-0")
        #expect(session.workspace.openStretches[id] == nil)
        await session.handleWindowWillClose()
    }

    @Test("Apagar a nota e desfazer devolve a nota com a escolha dela, também depois de reabrir o mural")
    func undoingTheDeletionBringsTheChoiceBack() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Dobra desfeita")
        let (session, note) = try await makeSession(library, route: route)
        let undo = UndoManager()
        // Cada ação do teste é um grupo, como um evento da interface.
        undo.groupsByEvent = false
        session.undoManager = undo
        session.setFoldsParagraphs(false, for: note)

        undo.beginUndoGrouping()
        session.delete(note)
        undo.endUndoGrouping()
        #expect(session.model?.item(id: note) == nil)
        undo.undo()
        #expect(session.model?.item(id: note) != nil, "o desfazer devolve a nota")
        #expect(session.foldOverrides == [note: false])
        #expect(session.workspace.foldOverrides == [note: false])
        await session.handleWindowWillClose()

        let reopened = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await reopened.load()
        #expect(reopened.foldOverrides == [note: false], "a escolha devolvida vai ao disco com a nota")
        await reopened.handleWindowWillClose()
    }

    @Test("A escolha de uma nota apagada sai do estado de visualização na carga seguinte")
    func theNextLoadDropsTheChoiceOfADeletedNote() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Dobra apagada")
        let (session, note) = try await makeSession(library, route: route)
        session.setFoldsParagraphs(false, for: note)
        session.delete(note)
        await session.handleWindowWillClose()

        let reopened = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await reopened.load()
        #expect(reopened.foldOverrides.isEmpty)
        #expect(reopened.workspace.foldOverrides.isEmpty)
        await reopened.handleWindowWillClose()
    }
}
