import AppKit
import ApplicationServices
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Os três menus da janela (Zoom e Compartilhar na barra, Destacar a cor na barra flutuante) têm de abrir pelo VoiceOver: cada
/// um precisa oferecer à acessibilidade a ação de apertar ou a de mostrar o menu. A medida é a árvore de acessibilidade do
/// próprio processo, a mesma que o VoiceOver lê, com um botão comum da barra como controle: sem a ação nele, a leitura não vale.
///
/// Ler a árvore liga a acessibilidade do SwiftUI no processo até o fim da rodada (ver `SidebarKeyboardReachTests`).
@Suite("Menus da janela abrem pela acessibilidade", .serialized)
@MainActor
struct ToolbarMenuAccessibilityTests {
    /// O botão comum da barra (controle) e os três menus.
    static let control = "murals-sidebar-button"
    static let menus = ["toolbar-zoom", "toolbar-share", "color-filter"]
    static let windowID = "toolbar-menus-accessibility-window"

    @Test("Zoom, Compartilhar e Destacar a cor oferecem apertar ou mostrar o menu, como um botão comum da barra")
    func menusOfferAnOpeningAction() async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        let session = tab.session
        await session.load()
        // O grupo de filtros pode estar desligado nos Ajustes de quem roda o teste; com uma cor escolhida ele aparece sempre.
        session.colorFilter = .green

        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        // A configuração gravada da pessoa trocaria os itens da barra: o teste parte do conjunto padrão e não grava nada.
        bar.toolbar.autosavesConfiguration = false
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_400, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier(Self.windowID)
        window.contentView = NSHostingView(rootView: RootView(session: session).environment(env.tabs))
        bar.install(in: window)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.toolbar = nil
            window.contentView = nil
        }
        await waitUntil("o mural ficar pronto", timeout: .seconds(10)) {
            session.restorationPhase == .ready && session.zoom.isInteractive
        }
        for _ in 0..<10 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }

        // Fora do ator principal: o pedido volta ao próprio processo, que o atende na fila principal.
        let ids = [Self.control] + Self.menus
        let measure = await Task.detached { Self.actionNames(window: Self.windowID, ids: ids) }.value
        let report = ids.map { "\($0): \(measure.actions[$0].map { $0.joined(separator: ", ") } ?? "não achado")" }
        Attachment.record(([measure.status] + report).joined(separator: "\n"), named: "acoes-de-acessibilidade.txt")

        let control = measure.actions[Self.control] ?? []
        try #require(control.contains("AXPress"), "controle sem AXPress, a leitura não vale: \(measure.status); \(report)")
        for menu in Self.menus {
            let actions = measure.actions[menu] ?? []
            #expect(actions.contains("AXPress") || actions.contains("AXShowMenu"), "\(menu) sem ação de abrir: \(report)")
        }
        await env.finish()
    }

    struct Measure: Sendable {
        var status: String
        var actions: [String: [String]]
    }

    /// As ações de acessibilidade dos elementos com os identificadores dados, dentro da janela marcada com `window`.
    nonisolated static func actionNames(window windowID: String, ids: [String]) -> Measure {
        let app = AXUIElementCreateApplication(getpid())
        AXUIElementSetMessagingTimeout(app, 10)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
        guard error == .success, let windows = value as? [AXUIElement] else {
            return Measure(status: "janelas: erro \(error.rawValue)", actions: [:])
        }
        guard let window = windows.first(where: { identifier(of: $0) == windowID }) else {
            return Measure(status: "janelas: \(windows.count), nenhuma com o id do teste", actions: [:])
        }
        var actions: [String: [String]] = [:]
        var queue = [window]
        var visited = 0
        while !queue.isEmpty, visited < 5_000 {
            let element = queue.removeFirst()
            visited += 1
            if let id = identifier(of: element), ids.contains(id), actions[id] == nil {
                var names: CFArray?
                let result = AXUIElementCopyActionNames(element, &names)
                actions[id] = result == .success ? (names as? [String] ?? []) : ["erro \(result.rawValue)"]
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
                let list = children as? [AXUIElement]
            {
                queue += list
            }
        }
        return Measure(status: "janelas: \(windows.count), elementos lidos: \(visited)", actions: actions)
    }

    nonisolated private static func identifier(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
