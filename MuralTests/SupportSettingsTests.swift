import AppKit
import ApplicationServices
import SwiftUI
import Testing

@testable import Mural

@Suite("Apoio nos Ajustes", .serialized)
@MainActor
struct SupportSettingsTests {
    @MainActor
    private final class Account {
        var country: String?
        var reads = 0
        var opened: [URL] = []
    }

    @Test(
        "O formulário real só oferece o apoio com loja americana e destino",
        arguments: [
            "USA", "BRA", "nil", "sem-URL", "en", "es", "fr", "de",
        ])
    func general(_ scenario: String) async throws {
        let account = Account()
        account.country = scenario == "nil" ? nil : scenario == "BRA" ? "BRA" : "USA"
        let profile = scenario == "sem-URL" ? nil : SupportStorefront.profileURL
        let enabled = account.country == "USA" && scenario != "sem-URL"
        let locale = Locale(identifier: ["de", "en", "es", "fr"].contains(scenario) ? scenario : "pt-BR")
        let changes = AsyncStream<Void>.makeStream()
        defer { changes.continuation.finish() }
        let support = SupportStorefront(profile: profile, changes: changes.stream) {
            account.reads += 1
            return account.country
        }
        func view(_ phase: ScenePhase) -> some View {
            GeneralSettingsView(loginItem: LoginItemModel(), support: support)
                .defaultAppStorage(AppearancePreferences.appDefaults)
                .environment(\.scenePhase, phase)
                .environment(\.locale, locale)
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        account.opened.append(url)
                        return .handled
                    }
                )
                .frame(width: 500, height: 570)
        }
        let host = NSHostingView(rootView: view(.active))
        let window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: 500, height: 570),
            styleMask: .borderless, backing: .buffered, defer: false)
        let id = UUID().uuidString
        window.setAccessibilityIdentifier(id)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        let button = "settings-support"
        let footer = "settings-support-footer"
        let control = "settings-quit"
        func measure() -> ToolbarMenuAccessibilityTests.Measure {
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            return ToolbarMenuAccessibilityTests.actionNames(window: id, ids: [button, footer, control])
        }
        await waitUntil("montar os Ajustes", timeout: .seconds(5)) {
            host.layoutSubtreeIfNeeded()
            return scrollView(in: host) != nil && (profile == nil || account.reads > 0)
        }
        let scroll = try #require(scrollView(in: host))
        let document = try #require(scroll.documentView)
        func scrollToEnd() {
            document.scroll(NSPoint(x: 0, y: document.isFlipped ? max(0, document.bounds.height - scroll.contentSize.height) : 0))
        }
        await waitUntil("exibir o fim do formulário", timeout: .seconds(5)) {
            scrollToEnd()
            let result = measure()
            return result.actions[control] != nil && (result.actions[button] != nil) == enabled
        }
        scrollToEnd()
        try await Task.sleep(for: .milliseconds(150))
        let result = measure()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "Geral-\(scenario).png")
        #expect(result.actions[control]?.contains("AXPress") == true)
        #expect((result.actions[footer] != nil) == enabled)
        #expect(account.opened.isEmpty)
        guard enabled else {
            #expect(result.actions[button] == nil)
            #expect(account.reads == (profile == nil ? 0 : 1))
            return
        }
        let destination = try #require(profile)
        let element = try #require(result.elements[button])
        #expect(result.details[button]?.contains("Ko-fi") == true)
        #expect(AXUIElementPerformAction(element, kAXPressAction as CFString) == .success)
        await waitUntil("interceptar o clique") { !account.opened.isEmpty }
        #expect(account.opened == [destination])
        guard scenario == "USA" else { return }
        account.country = "BRA"
        changes.continuation.yield()
        await waitUntil("ocultar após troca") { !support.isAvailable && measure().actions[button] == nil }
        #expect(measure().actions[footer] == nil)
        account.country = "USA"
        changes.continuation.yield()
        await waitUntil("reexibir após troca") { support.isAvailable && measure().actions[button] != nil }
        account.country = nil
        let second = try #require(measure().elements[button])
        #expect(AXUIElementPerformAction(second, kAXPressAction as CFString) == .success)
        await waitUntil("recusar clique sem loja") { !support.isAvailable && measure().actions[button] == nil }
        #expect(account.opened == [destination])
        account.country = "USA"
        changes.continuation.yield()
        await waitUntil("exibir antes de desativar") { support.isAvailable && measure().actions[button] != nil }
        host.rootView = view(.inactive)
        await waitUntil("ocultar nos Ajustes inativos") { !support.isAvailable && measure().actions[button] == nil }
        let reads = account.reads
        host.rootView = view(.active)
        await waitUntil("consultar novamente ao ativar") {
            account.reads > reads && support.isAvailable && measure().actions[button] != nil
        }
        window.contentView = nil
        await waitUntil("invalidar ao fechar os Ajustes") { !support.isAvailable }
        account.country = "BRA"
        window.contentView = NSHostingView(rootView: view(.active))
        await waitUntil("consultar na reabertura") { account.reads > reads + 1 }
        #expect(!support.isAvailable && account.opened == [destination])
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews {
            if let scroll = scrollView(in: child) { return scroll }
        }
        return nil
    }
}
