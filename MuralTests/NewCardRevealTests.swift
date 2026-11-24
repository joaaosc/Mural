import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Rolar até o cartão novo")
@MainActor
struct NewCardRevealTests {
    private let visible = CGRect(x: 500, y: 400, width: 1000, height: 600)

    @Test("Cartão inteiro na área visível não rola")
    func insideDoesNotScroll() {
        #expect(NewCardReveal.center(of: CGRect(x: 800, y: 600, width: 120, height: 150), visible: visible) == nil)
    }

    @Test("Cartão fora, ou só em parte, leva o mural até o centro dele")
    func outsideScrollsToCenter() {
        #expect(NewCardReveal.center(of: CGRect(x: 80, y: 80, width: 120, height: 150), visible: visible) == CGPoint(x: 140, y: 155))
        #expect(NewCardReveal.center(of: CGRect(x: 1450, y: 600, width: 120, height: 150), visible: visible) == CGPoint(x: 1510, y: 675))
    }

    @Test("Sem área visível medida não há rolagem")
    func emptyVisibleDoesNothing() {
        #expect(NewCardReveal.center(of: CGRect(x: 0, y: 0, width: 120, height: 150), visible: .zero) == nil)
    }

    // MARK: Pela sessão

    /// A janela medida em 07/11: lista de murais (240 pt) à esquerda, barra (52 pt) em cima, área útil de 1 000 × 748.
    private func metrics(offset: CGPoint) -> CanvasScrollMetrics {
        CanvasScrollMetrics(
            contentOffset: offset, containerSize: CGSize(width: 1_000, height: 748), contentSize: CGSize(width: 20_000, height: 15_000),
            contentInsets: EdgeInsets(top: 52, leading: 240, bottom: 0, trailing: 0),
            visibleRect: CGRect(origin: offset, size: CGSize(width: 1_240, height: 800)))
    }

    /// Um mural novo, aberto no começo e pronto. O desfazer da sessão é `weak`: quem chama o liga e o segura.
    private func makeReadySession(in directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Cartão novo"), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()
        let origin = CanvasZoom.origin
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics(offset: origin))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(
                boardID: session.boardID, generation: session.presentationGeneration,
                metrics: metrics(offset: session.restoreTarget ?? origin))
        }
        return session
    }

    /// A área útil em pontos do mural, como o revelar a mede.
    private func usableMuralRect(_ session: BoardWindowSession) -> CGRect {
        CanvasRenderCulling.logicalVisibleRect(
            session.zoom.usableRect.offsetBy(dx: -session.zoom.canvasOrigin.x, dy: -session.zoom.canvasOrigin.y), zoom: session.zoom.zoom)
    }

    @Test("Com 8 cartões em volta do centro, cada cartão novo (barra de criar, colar, pasta, texto) nasce na área útil, sem rolar")
    func newCardsLandInsideTheUsableArea() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNewCard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeReadySession(in: directory)
        // Com o desfazer da janela a criação passa por `recordCreation`, que toca a chegada e revela o cartão.
        let undoManager = UndoManager()
        session.undoManager = undoManager
        let model = try #require(session.model)
        #expect(session.restorationPhase == .ready)
        let anchor = try #require(session.visibleBoardAnchor)
        // Duas fileiras de 4 post-its a partir do centro, para a direita e para cima: o lugar livre mais perto fica ao lado. Para
        // cima, e não para baixo, por conta: a nota (240) que foge da fileira do centro precisa de meio post-it + vão + a nota
        // = 60 + 24 + 240 = 324 pt do lado livre, que a busca de passo 40 a partir da nota centrada arredonda para 360. Em cima
        // da âncora há 374 − 34 (meia barra de criar) = 340 pt; embaixo, 374 + 34 = 408. Com as fileiras para baixo a nota
        // subia e passava 20 pt da borda: a área útil desta janela não comporta, na grade da busca, a nota em cima dos vizinhos.
        let side = BoardLayout.cardSize(for: .sticky)
        for index in 0..<8 {
            let card = try #require(model.importText("Vizinho \(index)", as: .sticky))
            model.move(
                card.id,
                to: BoardPoint(
                    x: anchor.x - side.width / 2 + Double(index % 4) * (side.width + 24),
                    y: anchor.y - side.height / 2 - Double(index / 4) * (side.height + 24)))
        }
        // Depois de cada criação: o cartão está na área útil de agora (direto ou porque o mural rolou até ele, também quando a página
        // de edição fecha) e, havendo espaço perto do centro, nasceu nela sem precisar rolar.
        func check(_ label: String, frame: CGRect?, scrolledBefore: CanvasScrollRequest?) {
            guard let frame else {
                Issue.record("\(label): o cartão não foi criado")
                return
            }
            let usable = usableMuralRect(session)
            #expect(usable.contains(frame), "\(label): \(frame) fora da área útil \(usable)")
            #expect(session.zoom.scrollRequest == scrolledBefore, "\(label): nasceu fora e o mural precisou rolar")
        }

        for kind in [ItemKind.sticky, .text] {
            let before = session.zoom.scrollRequest
            let id = try #require(session.createCard(kind))
            session.setNoteDraft(NoteDraft(title: "Novo", text: "Escrito"), for: id)
            session.setNavigation(path: [], filter: nil)
            check("\(kind)", frame: model.item(id: id).map(SearchReveal.logicalFrame(of:)), scrolledBefore: before)
        }

        var before = session.zoom.scrollRequest
        let freeText = try #require(session.createFreeText())
        check("texto livre", frame: model.freeText(id: freeText).map(SearchReveal.logicalFrame(of:)), scrolledBefore: before)

        before = session.zoom.scrollRequest
        session.importPastedText(PendingPaste(text: "Colado", folderID: nil, anchor: session.visibleBoardAnchor), as: .sticky)
        let pasted = model.rootItems.first { $0.title == "Colado" }
        check("colar", frame: pasted.map(SearchReveal.logicalFrame(of:)), scrolledBefore: before)

        before = session.zoom.scrollRequest
        let folder = try #require(session.createFolder(named: "Pasta nova"))
        check("pasta", frame: model.item(id: folder).map(SearchReveal.logicalFrame(of:)), scrolledBefore: before)
        #expect(undoManager.canUndo, "a criação entrou no desfazer")
        await session.handleWindowWillClose()
    }

    /// Uma música e um lote de duas, cada caso num mural novo com a área útil tomada.
    @Test(
        "Música colada com a área útil tomada: o cartão, ou a caixa do lote, termina na área útil com o mural rolando até ele",
        arguments: [1, 2])
    func pastedMusicIsRevealedWhenTheUsableAreaIsFull(count: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNewCard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeReadySession(in: directory)
        let undoManager = UndoManager()
        session.undoManager = undoManager
        let model = try #require(session.model)
        let usable = try #require(session.visibleBoardRect)
        // Post-its lado a lado, com o vão mínimo, cobrindo a área útil e uma borda em volta: nenhum cartão novo cabe nela.
        let side = BoardLayout.cardSize(for: .sticky)
        var y = usable.minY - side.height
        while y < usable.maxY {
            var x = usable.minX - side.width
            while x < usable.maxX {
                let card = try #require(model.importText("Vizinho", as: .sticky))
                model.move(card.id, to: BoardPoint(x: x, y: y))
                x += side.width + 24
            }
            y += side.height + 24
        }

        let before = session.zoom.scrollRequest
        let drafts = [
            MusicDraft(snapshot: MusicSnapshot(kind: .song, title: "Faixa", subtitle: "Artista")),
            MusicDraft(snapshot: MusicSnapshot(kind: .playlist, libraryPlaylistName: "Lista", title: "Lista")),
        ]
        let ids = session.importMusic(
            Array(drafts.prefix(count)), into: nil, at: session.visibleBoardAnchor, artwork: nil, animation: nil)
        let frames = ids.compactMap { model.item(id: $0) }.map(SearchReveal.logicalFrame(of:))
        let first = try #require(frames.first)
        #expect(frames.count == count)
        let box = frames.dropFirst().reduce(first) { $0.union($1) }
        #expect(!usable.contains(box), "pré-condição: nasceu fora da área útil tomada")
        #expect(session.zoom.scrollRequest != before, "fora da área útil e o mural não rolou")
        // O mural centraliza a caixa: o meio dela fica na área útil, e ela inteira quando cabe.
        let now = try #require(session.visibleBoardRect)
        #expect(now.contains(CGPoint(x: box.midX, y: box.midY)), "\(box) longe da área útil depois de rolar \(now)")
        if box.width <= now.width, box.height <= now.height { #expect(now.contains(box), "\(box) fora de \(now)") }
        #expect(undoManager.canUndo, "a música colada entrou no desfazer")
        await session.handleWindowWillClose()
    }
}
