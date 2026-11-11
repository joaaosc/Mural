import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// A pasta em foco mora fora do corpo do mural: o ponteiro entrar e sair de uma pasta reavalia o véu, a prévia e a camada das
/// pastas, e não o mural com todos os cartões.
@Suite("Pasta em foco fora do corpo do mural", .serialized)
@MainActor
struct FolderFocusTests {
    /// Cores puras: as do sistema (`Color.red`) puxam um pouco dos outros canais.
    private static let red = Color(red: 1, green: 0, blue: 0)
    private static let blue = Color(red: 0, green: 0, blue: 1)

    @Test("Mostrar o mesmo foco de novo não muda nada; tirar o foco limpa as duas leituras")
    func showKeepsBothReadingsInStep() {
        let focus = FolderFocus()
        let folder = UUID()
        focus.show(folder)
        #expect(focus.folder == folder)
        #expect(focus.folderIgnoringObservation == folder)
        focus.show(folder)
        #expect(focus.folder == folder)
        focus.show(nil)
        #expect(focus.folder == nil)
        #expect(focus.folderIgnoringObservation == nil)
    }

    @Test("A camada que o modificador dá à pasta vale no ZStack: em foco ela fica acima do véu; sem foco, abaixo")
    func layerModifierRaisesTheFocusedFolderAboveTheVeil() throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let focus = FolderFocus()
        // Vermelho é a pasta; azul, uma camada na altura do véu, por cima dela no código (sem camada, ganharia o último).
        func topColor() throws -> RenderedPixel {
            try RenderedPixel.read(
                ZStack {
                    Self.red.modifier(
                        FolderFocusLayer(focus: focus, item: folder, resting: BoardFocus(), emphasis: 1, isGroupDragged: false))
                    Self.blue.zIndex(BoardFocus.veilLayer)
                }, size: CGSize(width: 10, height: 10), at: CGPoint(x: 5, y: 5))
        }
        let resting = try topColor()
        #expect(resting.blue > 0.9 && resting.red < 0.1, "sem foco, a pasta fica abaixo do véu: \(resting)")
        focus.show(folder.id)
        let focused = try topColor()
        #expect(focused.red > 0.9 && focused.blue < 0.1, "em foco, a pasta fica acima do véu: \(focused)")
    }

    @Test("Um cartão que não é pasta nem o arrastado não sobe com o foco")
    func otherCardsStayBelowTheVeil() throws {
        let note = BoardItem(kind: .text, title: "Nota")
        let focus = FolderFocus()
        focus.show(note.id)
        let pixel = try RenderedPixel.read(
            ZStack {
                Self.red.modifier(
                    FolderFocusLayer(focus: focus, item: note, resting: BoardFocus(), emphasis: 1, isGroupDragged: false))
                Self.blue.zIndex(BoardFocus.veilLayer)
            }, size: CGSize(width: 10, height: 10), at: CGPoint(x: 5, y: 5))
        #expect(pixel.blue > 0.9, "\(pixel)")
    }

    @Test("Entrar e sair do foco de uma pasta reavalia o véu, e não o corpo do mural")
    func focusChangesDoNotReevaluateTheCanvas() async throws {
        let model = BoardModel.preview()
        let folder = try #require(model.rootItems.first { $0.kind == .folder && !model.children(of: $0.id).isEmpty })
        let focus = FolderFocus()
        let host = NSHostingView(rootView: CanvasHost(model: model, focus: focus))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        let start = try await settled(host, focus)
        #expect(start.canvas > 0, "o mural deveria ter sido desenhado")
        #expect(start.veil > 0, "o véu deveria estar na árvore")

        focus.show(folder.id)
        let shown = try await settled(host, focus)
        #expect(shown.veil > start.veil, "o véu deveria ter visto a pasta entrar em foco")
        #expect(shown.canvas == start.canvas, "a pasta entrar em foco reavaliou o mural")

        focus.show(nil)
        let hidden = try await settled(host, focus)
        #expect(hidden.veil > shown.veil, "o véu deveria ter visto a pasta sair de foco")
        #expect(hidden.canvas == start.canvas, "a pasta sair de foco reavaliou o mural")
    }

    /// Desenha até as contagens pararem de mudar (a entrada e a saída da prévia animam por 0,25 s).
    private func settled(_ host: NSView, _ focus: FolderFocus) async throws -> FolderFocus.Evaluations {
        var last = focus.evaluations
        var stable = 0
        for _ in 0..<60 where stable < 5 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
            let now = focus.evaluations
            stable = now == last ? stable + 1 : 0
            last = now
        }
        return last
    }
}

/// O mural de exemplo com o foco do teste no ambiente, como o mural usa o próprio.
private struct CanvasHost: View {
    let model: BoardModel
    let focus: FolderFocus
    @Namespace private var namespace
    @State private var zoom = CanvasZoomController()
    private let boardID = BoardID()

    var body: some View {
        BoardCanvasView(
            model: model, hero: HeroContext(namespace: namespace, isEnabled: false, presented: []), filter: nil, zoom: zoom,
            onOpen: { _ in }, boardID: boardID, generation: 0
        )
        .environment(focus)
    }
}
