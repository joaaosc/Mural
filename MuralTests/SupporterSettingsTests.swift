import AppKit
import ApplicationServices
import StoreKitTest
import SwiftUI
import Testing

@testable import Mural

/// A seção do apoio dentro do formulário real dos Ajustes, numa janela fora da tela. Na mesma suíte da compra porque o ambiente de
/// testes da StoreKit é um só.
extension SupporterPurchaseTests {
    private enum ID {
        /// O botão com o preço, desenhado pela Apple no `ProductView`.
        static let buy = "Product View Offer Button"
        static let badge = "settings-supporter-badge"
        static let restore = "settings-supporter-restore"
        static let retry = "settings-supporter-retry"
        static let notice = "settings-supporter-notice"
        static let footer = "settings-supporter-footer"
    }
    /// `waitUntil` conta consultas, uma a cada 5 ms, e cada leitura da árvore leva perto de 50 ms: isto dá uns 5 s de espera.
    private static let formTimeout = Duration.milliseconds(500)

    @Test("Clicar no preço compra e troca a oferta pelo selo; o reembolso traz a oferta de volta", arguments: ["claro", "escuro"])
    func buyingFromSettings(appearance: String) async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        let form = SettingsForm(status: status, dark: appearance == "escuro")
        defer { form.close() }

        await waitUntil("a oferta aparecer", timeout: Self.formTimeout) { form.isReady(ID.buy) }
        #expect(form.shows(ID.restore) && form.shows(ID.footer) && !form.shows(ID.badge) && !form.shows(ID.notice))
        try form.capture("apoio-oferta-\(appearance)")

        try form.press(ID.buy)
        await waitUntil("o selo aparecer", timeout: Self.formTimeout) { form.shows(ID.badge) }
        #expect(!form.shows(ID.buy) && !form.shows(ID.restore) && form.shows(ID.footer))
        try form.capture("apoio-selo-\(appearance)")

        let bought = try #require(session.allTransactions().first)
        try session.refundTransaction(identifier: bought.identifier)
        await waitUntil("a oferta voltar", timeout: Self.formTimeout) { form.shows(ID.buy) && !form.shows(ID.badge) }
    }

    @Test("Sem produto há uma mensagem e nova tentativa, que mostra a oferta quando a loja volta")
    func unavailableProduct() async throws {
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        // A StoreKit guarda na memória o produto que outro teste já carregou; trocar de loja a obriga a buscar de novo.
        session.storefront = "USA"
        let form = SettingsForm(status: SupporterStatus(), dark: false)
        defer { form.close() }
        await waitUntil("a mensagem aparecer", timeout: Self.formTimeout) { form.shows(ID.retry) }
        #expect(!form.shows(ID.buy) && form.shows(ID.restore))
        try form.capture("apoio-indisponivel")

        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        try form.press(ID.retry)
        await waitUntil("a oferta aparecer", timeout: Self.formTimeout) { form.isReady(ID.buy) && !form.shows(ID.retry) }
    }

    @Test("Restaurar sem compra nenhuma responde na tela, em vez de não fazer nada")
    func restoringNothing() async throws {
        let form = SettingsForm(status: SupporterStatus(), dark: false)
        defer { form.close() }
        await waitUntil("o botão aparecer", timeout: Self.formTimeout) { form.shows(ID.restore) }
        try form.press(ID.restore)
        await waitUntil("a resposta aparecer", timeout: Self.formTimeout) { form.shows(ID.notice) }
        try form.capture("apoio-nada-a-restaurar")
    }

    @Test("Os textos do apoio existem nos cinco idiomas", arguments: ["pt-BR", "en", "es", "de", "fr"])
    func localized(language: String) throws {
        let url = try #require(
            Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
        for text in [
            "Você apoia o Buvard. Obrigado!", "O apoio não está disponível agora.", "Tentar de novo", "Restaurar compras",
            "O apoio é opcional e não libera recursos.", "Nenhuma compra para restaurar nesta conta da App Store.",
            "Não foi possível consultar a App Store. Tente de novo mais tarde.",
            "Não foi possível concluir a compra. Tente de novo mais tarde.",
            "A compra aguarda aprovação. O selo aparece aqui quando ela for aprovada.",
        ] {
            #expect(table[text] != nil, "falta “\(text)” em \(language)")
        }
    }

    /// Os Ajustes › Geral numa janela que nunca aparece na tela, rolados até a seção do apoio.
    @MainActor
    private final class SettingsForm {
        private let window: NSWindow
        private let host: NSView

        init(status: SupporterStatus, dark: Bool) {
            let view = GeneralSettingsView(loginItem: LoginItemModel(), supporter: status)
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
}
