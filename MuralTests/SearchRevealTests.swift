import CoreGraphics
import Foundation
import MuralKit
import MuralSearch
import SwiftUI
import Testing

@testable import Mural

/// Levar o mural até um resultado da busca: que nível abrir, que ponto centralizar e a espera pela restauração do canvas.
@Suite("Revelar resultado da busca")
@MainActor
struct SearchRevealTests {
    // MARK: Contas

    @Test("A trilha abre a pasta-mãe do cartão, também quando o cartão é uma pasta")
    func pathOpensTheParentLevel() {
        let folder = BoardItem(kind: .folder, title: "Clientes")
        let sub = BoardItem(kind: .folder, title: "Acme", parentID: folder.id)
        let note = BoardItem(kind: .text, title: "Ata", parentID: folder.id)
        let sticky = BoardItem(kind: .sticky, title: "Ligar", parentID: sub.id)
        let loose = BoardItem(kind: .sticky, title: "Solto")
        let board = Board(items: [folder, sub, note, sticky, loose])

        #expect(SearchReveal.path(to: loose.id, in: board) == [])
        #expect(SearchReveal.path(to: note.id, in: board) == [.collection(folder.id)])
        #expect(SearchReveal.path(to: sticky.id, in: board) == [.collection(folder.id), .collection(sub.id)])
        #expect(SearchReveal.path(to: sub.id, in: board) == [.collection(folder.id)])
    }

    @Test("O centro soma metade do tamanho mostrado à posição do canto")
    func logicalCenters() {
        let sticky = BoardItem(
            kind: .sticky, title: "Lista", position: BoardPoint(x: 100, y: 40), size: BoardSize(width: 200, height: 120))
        #expect(SearchReveal.logicalCenter(of: sticky) == CGPoint(x: 200, y: 100))
        let text = BoardFreeText(text: "Nota", position: BoardPoint(x: 20, y: 10), size: BoardSize(width: 300, height: 200))
        #expect(SearchReveal.logicalCenter(of: text) == CGPoint(x: 170, y: 110))
    }

    @Test("O deslocamento põe o centro no meio da janela, segue o zoom e não passa do começo do conteúdo")
    func scrollOffsetCentersAndClamps() {
        // A conta do revelar é a do clique no minimapa (`CanvasZoomController.scroll(toCenter:)`).
        let viewport = CGSize(width: 800, height: 600)
        let origin = CGPoint(x: 4096, y: 4096)
        let center = CGPoint(x: 100, y: 50)
        let window = CanvasScrollMetrics(contentOffset: .zero, containerSize: viewport, contentSize: .zero)

        let atOne = CanvasWorkspaceMath.targetOffset(centering: center, zoom: 1, origin: origin, in: window)
        #expect(atOne == CGPoint(x: 4096 + 100 - 400, y: 4096 + 50 - 300))
        let atHalf = CanvasWorkspaceMath.targetOffset(centering: center, zoom: 0.5, origin: origin, in: window)
        #expect(atHalf == CGPoint(x: 4096 + 50 - 400, y: 4096 + 25 - 300))
        // Perto da origem o alvo ficaria antes do conteúdo: para no recuo de cima (a barra da janela) e na borda esquerda.
        let underTheBar = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: viewport, contentSize: .zero,
            contentInsets: EdgeInsets(top: 52, leading: 0, bottom: 0, trailing: 0))
        let nearStart = CanvasWorkspaceMath.targetOffset(centering: CGPoint(x: 10, y: 10), zoom: 1, in: underTheBar)
        #expect(nearStart == CGPoint(x: 0, y: -52))
    }

    // MARK: Sessão e busca de verdade

    private func makeLibrary(with board: Board) async throws -> (BoardLibrary, BoardRoute, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SearchReveal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Vendas")
        var snapshot = try #require(try await library.open(route))
        snapshot.board = board
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        return (library, route, directory)
    }

    /// Faz o papel do canvas na tela: entrega a geometria até a restauração confirmar a posição (como em `RemindersSessionTests`).
    private func finishRestoration(_ session: BoardWindowSession) {
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
    }

    @Test("Revelar espera o canvas, abre a pasta-mãe, marca o cartão e centraliza o que está solto")
    func revealInLoadedSession() async throws {
        let folder = BoardItem(kind: .folder, title: "Clientes")
        let note = BoardItem(kind: .text, title: "Ata", parentID: folder.id, text: "Reunião com a Acme")
        let sticky = BoardItem(kind: .sticky, title: "Ligar", position: BoardPoint(x: 300, y: 200))
        let board = Board(items: [folder, note, sticky])
        let (library, route, directory) = try await makeLibrary(with: board)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let documents = SearchDocument.documents(for: board, boardID: session.boardID, boardName: "Vendas", updatedAt: .now)
        let noteDocument = try #require(documents.first { $0.id == .item(session.boardID, note.id) })
        let stickyDocument = try #require(documents.first { $0.id == .item(session.boardID, sticky.id) })

        // Sem a geometria do canvas a restauração não termina: revelar não faz nada e a espera desiste no teto.
        #expect(session.reveal(noteDocument) == false)
        #expect(session.path.isEmpty)
        #expect(await session.waitUntilReady(timeout: .milliseconds(150)) == false)
        finishRestoration(session)
        #expect(await session.waitUntilReady(timeout: .zero))

        #expect(session.reveal(noteDocument))
        #expect(session.path == [.collection(folder.id)])
        #expect(session.currentSelection == [note.id])

        #expect(session.reveal(stickyDocument) == false)
        #expect(session.path.isEmpty)
        #expect(session.currentSelection == [sticky.id])
        // A janela de teste mede 900 × 700 sem recuos: o centro do post-it vai para o meio dela.
        let center = SearchReveal.logicalCenter(of: sticky)
        let zoom = session.zoom.zoom
        let expected = CGPoint(x: CanvasZoom.origin.x + center.x * zoom - 450, y: CanvasZoom.origin.y + center.y * zoom - 350)
        #expect(session.zoom.scrollRequest?.point == expected)
        await session.handleWindowWillClose()
    }

    @Test("Abrir um resultado dentro de pasta publica o pedido de rolagem, que só o mesmo id consome")
    func openPublishesPendingReveal() async throws {
        let folder = BoardItem(kind: .folder, title: "Clientes")
        let note = BoardItem(kind: .text, title: "Ata", parentID: folder.id, text: "Reunião com a Acme")
        let (library, _, directory) = try await makeLibrary(with: Board(items: [folder, note]))
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let search = LibrarySearchModel(library: library)
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        // Pelo título: um achado no TEXTO de uma nota abre a página dela com a busca interna (`SearchNoteRevealTests`).
        search.query = "ata"
        for _ in 0..<100 where search.results == nil { try await Task.sleep(for: .milliseconds(50)) }
        let hit = try #require(search.results?.groups.first?.hits.first)

        search.open(hit, tabs: tabs)
        let session = try #require(tabs.selected?.session)
        for _ in 0..<100 where session.restorationPhase != .awaitingLayout { try await Task.sleep(for: .milliseconds(20)) }
        #expect(search.pendingReveal == nil)
        finishRestoration(session)
        for _ in 0..<100 where search.pendingReveal == nil { try await Task.sleep(for: .milliseconds(20)) }

        let reveal = try #require(search.pendingReveal)
        #expect(reveal.boardID == session.boardID)
        #expect(reveal.itemID == note.id)
        #expect(session.path == [.collection(folder.id)])
        #expect(session.currentSelection == [note.id])
        search.consumeReveal(reveal.id &+ 1)
        #expect(search.pendingReveal == reveal)
        search.consumeReveal(reveal.id)
        #expect(search.pendingReveal == nil)
        await tabs.closeAll()
    }
}
