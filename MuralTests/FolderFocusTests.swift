import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

// As contagens de avaliação e `BoardModel.preview()` só existem em DEBUG: sem isto o alvo de testes não compila em Release.
#if DEBUG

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

    @Test("Tarefas de entrada não retêm o foco depois que a view sai")
    func pendingEntryDoesNotRetainFocus() async {
        var focus: FolderFocus? = FolderFocus()
        weak let weakFocus = focus
        focus?.pointerMoved(over: UUID(), inside: true, isIdle: true, isDragging: { false })

        focus = nil
        await Task.yield()

        #expect(weakFocus == nil)
    }

    /// Se o cartão fica acima do véu: vermelho é o cartão, com o modificador de camada; azul, uma camada na altura do véu, por cima
    /// dele no código (sem camada, ganharia o último).
    private func isAboveTheVeil(
        _ item: BoardItem, _ focus: FolderFocus, resting: BoardFocus = BoardFocus(), isGroupDragged: Bool = false
    ) throws -> Bool {
        let pixel = try RenderedPixel.read(
            ZStack {
                Self.red.modifier(
                    FolderFocusLayer(focus: focus, item: item, resting: resting, emphasis: 1, isGroupDragged: isGroupDragged))
                Self.blue.zIndex(BoardFocus.veilLayer)
            }, size: CGSize(width: 10, height: 10), at: CGPoint(x: 5, y: 5))
        try #require((pixel.red > 0.9) != (pixel.blue > 0.9), "um dos dois deveria estar por cima: \(pixel)")
        return pixel.red > 0.9
    }

    @Test("A camada que o modificador dá à pasta vale no ZStack: em foco ela fica acima do véu; sem foco, abaixo")
    func layerModifierRaisesTheFocusedFolderAboveTheVeil() throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let focus = FolderFocus()
        #expect(try !isAboveTheVeil(folder, focus), "sem foco, a pasta fica abaixo do véu")
        focus.show(folder.id)
        #expect(try isAboveTheVeil(folder, focus), "em foco, a pasta fica acima do véu")
    }

    @Test("Um cartão que não é pasta nem o arrastado não sobe com o foco")
    func otherCardsStayBelowTheVeil() throws {
        let note = BoardItem(kind: .text, title: "Nota")
        let focus = FolderFocus()
        focus.show(note.id)
        #expect(try !isAboveTheVeil(note, focus))
    }

    // MARK: Saída do foco: o véu ainda some na tela

    @Test("Saindo do foco, a pasta continua acima do véu enquanto ele some; outra pasta em foco a solta na hora")
    func leavingFolderStaysAboveTheVeilWhileItFades() throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let other = BoardItem(kind: .folder, title: "Outra")
        let focus = FolderFocus()
        focus.show(folder.id)
        focus.show(nil)
        #expect(try isAboveTheVeil(folder, focus), "a pasta caiu para baixo do véu, que ainda estava na tela")
        #expect(try !isAboveTheVeil(other, focus), "só a pasta que saiu fica acima do véu")
        focus.show(other.id)
        #expect(try !isAboveTheVeil(folder, focus), "com outra pasta em foco, a que saiu volta para baixo do véu")
        #expect(try isAboveTheVeil(other, focus))
    }

    @Test(
        "O arrasto que tira o foco deixa o cartão arrastado (sozinho ou em grupo) acima do véu enquanto ele some",
        arguments: [false, true])
    func draggedCardStaysAboveTheVeilWhileItFades(isGroupDragged: Bool) throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let sticky = BoardItem(kind: .sticky, title: "Post-it")
        let focus = FolderFocus()
        let resting = BoardFocus(dragged: sticky.id)
        focus.show(folder.id)
        #expect(try isAboveTheVeil(sticky, focus, resting: resting, isGroupDragged: isGroupDragged), "controle: com o véu montado")
        // O arrasto começa: o foco é zerado na hora, e o véu ainda some na tela.
        focus.show(nil)
        #expect(
            try isAboveTheVeil(sticky, focus, resting: resting, isGroupDragged: isGroupDragged),
            "o cartão arrastado caiu para baixo do véu, que ainda estava na tela")
    }

    @Test("O véu só solta quem estava acima dele quando termina de sumir; coberto por uma página, solta logo", arguments: [false, true])
    func veilReleasesTheLeavingFolderOnlyWhenItIsGone(isCovered: Bool) async throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let focus = FolderFocus()
        let window = Self.window(
            showing: FolderFocusVeil(focus: focus, isCovered: isCovered)
                .frame(width: 100, height: 100))
        defer { Self.close(window) }
        focus.show(folder.id)
        try await Self.pump(window, for: .milliseconds(600))

        focus.show(nil)
        let exit = ContinuousClock.now
        if !isCovered {
            #expect(try isAboveTheVeil(folder, focus), "a pasta caiu para baixo do véu logo na saída")
        }
        // A saída anima por 0,25 s: até 0,1 s a pasta continua acima dele, em qualquer carga da máquina (o relógio da animação
        // é o de parede). Depois, o véu sai da árvore e a pasta volta à camada de repouso.
        var released = false
        while !released, ContinuousClock.now - exit < .seconds(3) {
            try await Self.pump(window, for: .milliseconds(20))
            released = try !isAboveTheVeil(folder, focus)
            if !isCovered, ContinuousClock.now - exit < .milliseconds(100) {
                #expect(!released, "a pasta voltou para baixo do véu antes de ele sumir")
            }
        }
        #expect(released, "a pasta ficou presa acima do véu depois de ele sumir")
    }

    @Test("Voltar e sair de novo antes de o véu sumir: o fim da primeira saída não solta a pasta no meio da segunda")
    func staleExitDoesNotReleaseTheFolder() async throws {
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let focus = FolderFocus()
        let window = Self.window(
            showing: FolderFocusVeil(focus: focus, isCovered: false).frame(width: 100, height: 100))
        defer { Self.close(window) }
        focus.show(folder.id)
        try await Self.pump(window, for: .milliseconds(600))
        focus.show(nil)
        try await Self.pump(window, for: .milliseconds(150))
        focus.show(folder.id)
        try await Self.pump(window, for: .milliseconds(60))
        focus.show(nil)
        let secondExit = ContinuousClock.now
        // A primeira saída terminaria (0,25 s depois dela) dentro destes 0,2 s da segunda.
        while ContinuousClock.now - secondExit < .milliseconds(200) {
            #expect(try isAboveTheVeil(folder, focus), "a pasta caiu para baixo do véu no meio da segunda saída")
            try await Self.pump(window, for: .milliseconds(20))
        }
        var released = false
        while !released, ContinuousClock.now - secondExit < .seconds(3) {
            try await Self.pump(window, for: .milliseconds(20))
            released = try !isAboveTheVeil(folder, focus)
        }
        #expect(released, "a pasta ficou presa acima do véu")
    }

    // MARK: Saída adiada pelo ponteiro

    @Test("Sair da pasta espera a folga; voltar antes dela, à pasta ou à prévia (a mesma pasta), cancela a saída")
    func returningBeforeTheGraceKeepsTheFocus() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.folder == folder }, "a pasta deveria entrar em foco depois da espera")
        focus.pointerMoved(over: folder, inside: false, isIdle: true, isDragging: { false })
        #expect(focus.folder == folder, "sair não tira o foco na hora")
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        // O dobro da folga: a saída cancelada não volta a valer, com qualquer carga na máquina.
        try await Task.sleep(for: FolderFocus.exitGrace * 2)
        #expect(focus.folder == folder, "a saída cancelada tirou o foco")
        #expect(focus.exitTask == nil)
    }

    @Test("Sem voltar, o foco sai depois da folga e o véu passa a sumir")
    func leavingForGoodDropsTheFocusAfterTheGrace() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.folder == folder })
        focus.pointerMoved(over: folder, inside: false, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.folder == nil }, "o foco não saiu depois da folga")
        #expect(focus.leaving == folder, "a pasta fica acima do véu enquanto ele some")
        #expect(focus.pointerFolder == nil)
    }

    @Test("Um arrasto começado durante a espera tira o foco no fim dela, mesmo com o ponteiro de volta na pasta")
    func dragStartedDuringTheGraceDropsTheFocus() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.folder == folder })
        focus.pointerMoved(over: folder, inside: false, isIdle: true, isDragging: { true })
        // Com o arrasto em curso, o ponteiro só anota a pasta: não cancela a saída nem põe foco.
        focus.pointerMoved(over: folder, inside: true, isIdle: false, isDragging: { true })
        #expect(focus.pointerFolder == folder)
        #expect(try await Self.waitFor { focus.folder == nil }, "o arrasto segurou a prévia")
        #expect(focus.pointerFolder == folder, "a pasta sob o ponteiro segue anotada para o fim do arrasto")
    }

    // MARK: Entrada adiada pelo ponteiro

    @Test("Com o mural parado, a pasta só entra em foco depois de o ponteiro ficar um instante sobre ela")
    func enteringWaitsForTheIntent() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        #expect(focus.folder == nil, "a prévia abriu na hora, sem esperar a intenção")
        #expect(try await Self.waitFor { focus.folder == folder }, "a pasta não entrou em foco depois da espera")
    }

    @Test("Passar o ponteiro de raspão, saindo antes da espera, não abre a prévia nem deixa véu")
    func leavingBeforeTheIntentShowsNothing() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        focus.pointerMoved(over: folder, inside: false, isIdle: true, isDragging: { false })
        try await Task.sleep(for: .milliseconds(600))
        #expect(focus.folder == nil && focus.leaving == nil, "a passagem de raspão abriu a prévia")
    }

    @Test("Um arrasto começado durante a espera não abre a prévia")
    func dragStartedDuringTheIntentShowsNothing() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { true })
        try await Task.sleep(for: .milliseconds(600))
        #expect(focus.folder == nil, "a prévia abriu no meio do arrasto")
    }

    @Test("Com uma pasta em foco, ou com o véu dela ainda sumindo, passar para outra pasta troca na hora", arguments: [false, true])
    func switchingFoldersIsImmediate(afterLeaving: Bool) async throws {
        let first = UUID()
        let second = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: first, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.folder == first })
        if afterLeaving {
            focus.pointerMoved(over: first, inside: false, isIdle: true, isDragging: { false })
            #expect(try await Self.waitFor { focus.folder == nil })
            #expect(focus.leaving == first, "o véu ainda some com a primeira pasta acima dele")
        }
        focus.pointerMoved(over: second, inside: true, isIdle: true, isDragging: { false })
        focus.pointerMoved(over: first, inside: false, isIdle: true, isDragging: { false })
        #expect(focus.folder == second, "a troca de pasta esperou de novo")
    }

    @Test("A prévia só é montada depois de o ponteiro ficar um pouco na pasta; entrar em foco ou sair a desfaz")
    func arrivingMarksTheFolderUntilItEntersOrLeaves() async throws {
        let folder = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
        #expect(focus.arriving == nil, "a prévia foi montada sem o ponteiro parar na pasta")
        #expect(try await Self.waitFor { focus.arriving == folder })
        #expect(try await Self.waitFor { focus.folder == folder })
        #expect(focus.arriving == nil)

        let other = UUID()
        focus.show(nil)
        focus.veilDidLeave(after: focus.exits)
        focus.pointerMoved(over: other, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor { focus.arriving == other })
        focus.pointerMoved(over: other, inside: false, isIdle: true, isDragging: { false })
        #expect(focus.arriving == nil && focus.folder == nil)
    }

    @Test("Passar o ponteiro de raspão por várias pastas não monta a prévia de nenhuma")
    func sweepingOverFoldersMountsNothing() async throws {
        let folders = [UUID(), UUID(), UUID()]
        let focus = FolderFocus()
        var mounted = false
        for folder in folders {
            focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { false })
            try await Task.sleep(for: .milliseconds(30))
            mounted = mounted || focus.arriving != nil
            focus.pointerMoved(over: folder, inside: false, isIdle: true, isDragging: { false })
        }
        try await Task.sleep(for: .milliseconds(400))
        #expect(!mounted && focus.arriving == nil && focus.folder == nil, "a passagem de raspão montou uma prévia")
    }

    @Test("Trocar de pasta durante a espera recomeça a espera na nova, e só ela entra em foco")
    func switchingFoldersDuringTheIntentRestartsIt() async throws {
        let first = UUID()
        let second = UUID()
        let focus = FolderFocus()
        focus.pointerMoved(over: first, inside: true, isIdle: true, isDragging: { false })
        try await Task.sleep(for: .milliseconds(150))
        focus.pointerMoved(over: second, inside: true, isIdle: true, isDragging: { false })
        focus.pointerMoved(over: first, inside: false, isIdle: true, isDragging: { false })
        #expect(focus.folder == nil, "a troca de pasta não deveria pular a espera")
        #expect(focus.arriving != first, "a prévia da primeira pasta continuou montada")
        #expect(try await Self.waitFor { focus.folder == second })
        #expect(focus.leaving == nil, "a primeira pasta nunca entrou em foco")
    }

    @Test("Um arrasto que começa no meio da espera (o mural deixa de estar livre) não deixa a pasta entrar em foco")
    func becomingBusyDuringTheIntentShowsNothing() async throws {
        final class Flag { var isOn = false }
        let folder = UUID()
        let focus = FolderFocus()
        let dragging = Flag()
        focus.pointerMoved(over: folder, inside: true, isIdle: true, isDragging: { dragging.isOn })
        dragging.isOn = true
        focus.pointerMoved(over: folder, inside: true, isIdle: false, isDragging: { dragging.isOn })
        try await Task.sleep(for: .milliseconds(600))
        #expect(focus.folder == nil, "a prévia abriu no meio do arrasto")
        #expect(focus.pointerFolder == folder, "a pasta sob o ponteiro segue anotada para o fim do arrasto")
    }

    @Test("A pasta apagada durante a espera não entra em foco: nada de véu ligado sem prévia")
    func folderDeletedDuringTheIntentShowsNothing() async throws {
        let model = BoardModel.preview()
        let folder = try #require(model.rootItems.first { $0.kind == .folder })
        let focus = FolderFocus()
        let host = NSHostingView(rootView: CanvasHost(model: model, focus: focus))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { Self.close(window) }
        _ = try await settled(host, focus)

        focus.pointerMoved(over: folder.id, inside: true, isIdle: true, isDragging: { false })
        model.delete(folder.id)
        try await Self.pump(window, for: .milliseconds(600))
        #expect(focus.folder == nil, "a pasta apagada entrou em foco e ligou o véu")
        #expect(focus.pointerFolder == nil)
    }

    @Test("Ligar uma ferramenta de desenho tira o foco, esquece a pasta sob o ponteiro, e o véu solta a pasta ao sumir")
    func drawingToolClearsTheFocus() async throws {
        let model = BoardModel.preview()
        let folder = try #require(model.rootItems.first { $0.kind == .folder })
        let name = "MuralFolderFocusTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let tools = InkToolbox(defaults: defaults)
        let focus = FolderFocus()
        let host = NSHostingView(rootView: CanvasHost(model: model, focus: focus, inkTools: tools))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { Self.close(window) }
        _ = try await settled(host, focus)

        focus.pointerMoved(over: folder.id, inside: true, isIdle: true, isDragging: { false })
        #expect(try await Self.waitFor(window) { focus.folder == folder.id })
        tools.select(.highlighter)
        _ = try await settled(host, focus)
        #expect(focus.folder == nil, "a ferramenta de desenho deveria fechar a prévia")
        #expect(focus.pointerFolder == nil, "a pasta sob o ponteiro reabriria a prévia ao soltar")
        #expect(try await Self.waitFor(window) { focus.leaving == nil }, "o véu sumiu e deveria ter soltado a pasta")
    }

    /// Espera a condição, com prazo folgado para a máquina ocupada, deixando a janela (se houver) desenhar enquanto isso.
    private static func waitFor(_ window: NSWindow? = nil, _ condition: () -> Bool) async throws -> Bool {
        let start = ContinuousClock.now
        while !condition() {
            guard ContinuousClock.now - start < .seconds(3) else { return false }
            if let window { try await pump(window, for: .milliseconds(10)) } else { try await Task.sleep(for: .milliseconds(10)) }
        }
        return true
    }

    /// Uma janela sem borda atrás das outras: fora dela o SwiftUI não anima nem tira da árvore o que sai com transição.
    private static func window(showing view: some View) -> NSWindow {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        return window
    }

    private static func close(_ window: NSWindow) {
        window.orderOut(nil)
        window.contentView = nil
    }

    /// Deixa a janela desenhar por um tempo, em passos curtos.
    private static func pump(_ window: NSWindow, for duration: Duration) async throws {
        let start = ContinuousClock.now
        repeat {
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        } while ContinuousClock.now - start < duration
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

    @Test("O ponteiro entrar e sair de um post-it mostra e esconde a alça sem reavaliar o corpo do mural")
    func resizableHoverDoesNotReevaluateTheCanvas() async throws {
        let model = BoardModel.preview()
        let sticky = try #require(model.rootItems.first { BoardLayout.isResizable($0) })
        let focus = FolderFocus()
        let hover = ResizableHover()
        let host = NSHostingView(rootView: CanvasHost(model: model, focus: focus, resizableHover: hover))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { Self.close(window) }

        let start = try await settled(host, focus)
        #expect(start.canvas > 0, "o mural deveria ter sido desenhado")
        hover.set(.item(sticky.id))
        let shown = try await settled(host, focus)
        hover.set(nil)
        let hidden = try await settled(host, focus)
        #expect(shown.canvas == start.canvas && hidden.canvas == start.canvas, "o ponteiro sobre o post-it reavaliou o mural")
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
    var inkTools: InkToolbox? = nil
    var resizableHover: ResizableHover? = nil
    @Namespace private var namespace
    @State private var zoom = CanvasZoomController()
    private let boardID = BoardID()

    var body: some View {
        BoardCanvasView(
            model: model, hero: HeroContext(namespace: namespace, isEnabled: false, presented: []), filter: nil, zoom: zoom,
            onOpen: { _ in }, boardID: boardID, generation: 0, inkTools: inkTools
        )
        .environment(focus)
        .environment(resizableHover)
    }
}
#endif
