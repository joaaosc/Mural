import AppKit
import ApplicationServices
import SwiftUI
import Testing

@testable import Mural

/// Uma aba dos Ajustes numa janela que nunca aparece na tela, rolada até o fim, lida como um leitor de tela a lê.
@MainActor
final class OffscreenForm {
    private let window: NSWindow
    private let host: NSView

    init(_ content: some View, dark: Bool = false) {
        let view =
            content
            .defaultAppStorage(AppearancePreferences.appDefaults)
            .environment(\.locale, Locale(identifier: "pt-BR"))
            .frame(width: 500, height: 570)
        host = NSHostingView(rootView: view)
        window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: 500, height: 570),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        // O SwiftUI só monta a árvore de acessibilidade com um leitor ligado: esta consulta ao próprio processo faz esse papel.
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    func shows(_ id: String) -> Bool { element(id) != nil }

    /// O botão da Apple existe, desabilitado, enquanto o preço carrega: clicar antes não compra nada.
    func isReady(_ id: String) -> Bool {
        let getter = NSSelectorFromString("isAccessibilityEnabled")
        guard let button = element(id), button.responds(to: getter), let method = button.method(for: getter) else { return false }
        return unsafeBitCast(method, to: (@convention(c) (NSObject, Selector) -> Bool).self)(button, getter)
    }

    func press(_ id: String) throws {
        _ = try #require(element(id)).perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    /// A árvore lida de dentro do processo, pelos getters (os nós do SwiftUI não adotam o protocolo em Swift): a lista de
    /// janelas da acessibilidade do sistema fica vazia quando o app não está no Space da frente.
    private func element(_ id: String) -> NSObject? {
        scrollToEnd()
        var queue: [Any] = [host]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if Self.read(node, "accessibilityIdentifier") as? String == id { return node }
            queue += Self.read(node, "accessibilityChildren") as? [Any] ?? []
        }
        return nil
    }

    private static func read(_ node: NSObject, _ getter: String) -> Any? {
        let selector = NSSelectorFromString(getter)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }

    func capture(_ name: String) throws {
        scrollToEnd()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private func scrollToEnd() {
        host.layoutSubtreeIfNeeded()
        guard let scroll = Self.scrollView(in: host), let document = scroll.documentView else { return }
        document.scroll(NSPoint(x: 0, y: document.isFlipped ? max(0, document.bounds.height - scroll.contentSize.height) : 0))
        window.displayIfNeeded()
    }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = scrollView(in: child) { return scroll }
        }
        return nil
    }
}
