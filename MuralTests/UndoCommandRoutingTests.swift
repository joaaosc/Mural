import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O Desfazer e o Refazer do menu Editar (o que o ⌘Z e o ⇧⌘Z mandam) com o mural de verdade numa janela, pela cadeia de
/// respondedores do AppKit a partir do primeiro respondedor da janela.
///
/// O mural não registra `undo:` nem `redo:` com `onCommand`: com a ação `nil`, o SwiftUI continua dono do comando e o desliga,
/// e o ⌘Z de todo o resto pararia de funcionar com o mural em foco. A forma nas alças entra no desfazer ao ser solta
/// (`registerShapeCreation`), e o desfazer da própria janela a conclui e a tira.
@Suite("Desfazer do menu Editar no mural", .serialized)
@MainActor
struct UndoCommandRoutingTests {
    private static func menuItem(_ action: String, in menu: NSMenu?) -> NSMenuItem? {
        guard let menu else { return nil }
        for item in menu.items {
            if item.action == Selector((action)) { return item }
            if let found = menuItem(action, in: item.submenu) { return found }
        }
        return nil
    }

    /// O alvo que o AppKit acha para uma ação mandada a `nil`: o primeiro da cadeia de respondedores, a partir do primeiro
    /// respondedor da janela, que responde à ação ou indica quem responde (`supplementalTarget`). É o caminho do menu Editar,
    /// sem depender de o app dos testes estar ativo (sem app ativo não há janela-chave).
    private static func target(for action: Selector, in window: NSWindow, sender: Any?) -> AnyObject? {
        var responder: NSResponder? = window.firstResponder
        while let current = responder {
            if current.responds(to: action) { return current }
            if let supplemental = current.supplementalTarget(forAction: action, sender: sender) {
                return supplemental as AnyObject
            }
            responder = current.nextResponder
        }
        return nil
    }

    /// O que o menu faz com o item: valida com o alvo achado e, se ligado, manda a ação a ele.
    @discardableResult
    private static func perform(_ item: NSMenuItem, in window: NSWindow) -> (enabled: Bool, target: String) {
        guard let action = item.action, let target = target(for: action, in: window, sender: item) else {
            return (false, "nenhum")
        }
        let name = String(describing: type(of: target))
        let enabled: Bool
        if let validator = target as? NSMenuItemValidation {
            enabled = validator.validateMenuItem(item)
        } else if let validator = target as? NSUserInterfaceValidations {
            enabled = validator.validateUserInterfaceItem(item)
        } else {
            enabled = true
        }
        if enabled { NSApp.sendAction(action, to: target, from: item) }
        return (enabled, name)
    }

    @Test("Com o mural em foco o Desfazer vai para a janela e diz Desenhar; com a forma nas alças, ele a conclui e a tira")
    func editMenuUndoesThePendingShape() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralUndoRouting-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Desfazer pelo menu")
        // Preferências da caixa de ferramentas só deste teste: ligar a forma conta o lembrete de manter pressionado.
        let suite = "MuralUndoRoutingInk-\(UUID().uuidString)"
        let inkDefaults = try #require(UserDefaults(suiteName: suite))
        defer { inkDefaults.removePersistentDomain(forName: suite) }
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), usesOnDeviceModel: false, inkDefaults: inkDefaults)
        await session.load()
        let model = try #require(session.model)

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled, .closable], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: RootView(session: session))
        host.sizingOptions = []
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        await waitUntil("o mural terminar de abrir") { session.restorationPhase == .ready }
        let undoManager = try #require(window.undoManager)
        await waitUntil("o mural receber o desfazer da janela") { session.undoManager === undoManager }
        // Cada passo é um grupo, como um evento da interface.
        undoManager.groupsByEvent = false
        #expect(window.firstResponder is NSView, "uma view do mural é o primeiro respondedor: a cadeia passa pelo SwiftUI")
        let undoItem = try #require(Self.menuItem("undo:", in: NSApp.mainMenu), "o menu Editar tem Desfazer")
        let redoItem = try #require(Self.menuItem("redo:", in: NSApp.mainMenu), "o menu Editar tem Refazer")

        // A forma solta vai para as alças, fora do mural, com a entrada no desfazer.
        session.selectInkShape(.rectangle)
        undoManager.beginUndoGrouping()
        session.ink.beginPendingShape(
            InkShapes.Draft(.rectangle, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 200, y: 120)))
        undoManager.endUndoGrouping()
        let id = try #require(session.ink.pendingShape?.id)
        #expect(model.board.ink.isEmpty)

        let undone = Self.perform(undoItem, in: window)
        #expect(undone.target == "NSWindow", "nada no mural segura o ⌘Z: \(undone.target)")
        #expect(undone.enabled, "o Desfazer está ligado")
        #expect(undoItem.title.hasSuffix("Desenhar"), "o menu diz o que desfaz: \(undoItem.title)")
        #expect(!session.ink.hasPendingShape, "o ⌘Z concluiu a forma")
        #expect(model.board.ink.isEmpty, "e a tirou do mural")

        let redone = Self.perform(redoItem, in: window)
        #expect(redone.enabled, "o Refazer está ligado")
        #expect(model.board.ink.map(\.id) == [id], "o ⇧⌘Z devolve a forma")
        #expect(session.ink.isActive, "a ferramenta continua ligada")
        await session.handleWindowWillClose()
    }
}
