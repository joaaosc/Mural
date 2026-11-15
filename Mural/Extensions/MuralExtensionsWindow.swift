import AppKit
import ExtensionFoundation
import ExtensionKit
import MuralExtensions
import SwiftUI

extension AppExtensionPoint {
    @Definition
    static var muralCommands: AppExtensionPoint {
        Name("MuralCommands")
        Scope(restriction: .none)
        EnhancedSecurity(true)
    }
}

@MainActor
enum MuralExtensionsWindow {
    private static var window: NSWindow?
    private(set) static var model: MuralExtensionRunModel?
    private static let delegate = WindowDelegate()

    static func open(tabs: MuralTabs, identity: AppExtensionIdentity? = nil, command: ExtensionCommand? = nil) {
        if let window, let model {
            // Execução em curso, autorização aberta ou resultado ainda não guardado: só traz a janela, sem trocar o conteúdo.
            if model.running || model.hasUnsavedResult || model.authorization != nil {
                if identity != nil { model.error = "Termine, guarde ou descarte o resultado atual antes de executar outro comando." }
            } else {
                if model.tabs !== tabs { install(MuralExtensionRunModel(tabs: tabs), in: window) }
                self.model?.request(identity: identity, command: command)
            }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSViewController())
        window.title = "Extensões"
        window.setContentSize(NSSize(width: 640, height: 720))
        window.contentMinSize = NSSize(width: 520, height: 560)
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = delegate
        self.window = window
        install(MuralExtensionRunModel(tabs: tabs), in: window)
        model?.request(identity: identity, command: command)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private static func install(_ model: MuralExtensionRunModel, in window: NSWindow) {
        self.model = model
        window.contentViewController = NSHostingController(rootView: MuralExtensionsView(model: model))
    }

    /// `.onDisappear` da view não é garantido ao fechar uma janela que continua viva (`isReleasedWhenClosed = false`): quem
    /// cancela o envio é o fechamento da janela.
    private final class WindowDelegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) { MuralExtensionsWindow.model?.cancel() }
    }
}

struct ExtensionBrowser: NSViewControllerRepresentable {
    func makeNSViewController(context: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(_ controller: EXAppExtensionBrowserViewController, context: Context) {}
}
