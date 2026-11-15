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

    static func open(tabs: MuralTabs, identity: AppExtensionIdentity? = nil, command: ExtensionCommand? = nil) {
        if let window {
            window.contentViewController = NSHostingController(
                rootView: MuralExtensionsView(tabs: tabs, initialIdentity: identity, initialCommand: command))
            window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = NSHostingController(
            rootView: MuralExtensionsView(tabs: tabs, initialIdentity: identity, initialCommand: command))
        let window = NSWindow(contentViewController: controller)
        window.title = "Extensões"
        window.setContentSize(NSSize(width: 600, height: 480))
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.isReleasedWhenClosed = false
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
}

struct ExtensionBrowser: NSViewControllerRepresentable {
    func makeNSViewController(context: Context) -> EXAppExtensionBrowserViewController {
        EXAppExtensionBrowserViewController()
    }

    func updateNSViewController(_ controller: EXAppExtensionBrowserViewController, context: Context) {}
}
