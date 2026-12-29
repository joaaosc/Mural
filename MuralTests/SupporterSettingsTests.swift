import AppKit
import StoreKitTest
import SwiftUI
import Testing

@testable import Mural

/// A seção do apoio dentro do formulário real dos Ajustes, numa janela fora da tela. Na mesma suíte da compra porque o ambiente de
/// testes da StoreKit é um só.
extension AppPurchasesTests {
    private enum ID {
        /// O botão com o preço, desenhado pela Apple no `ProductView`.
        static let buy = "Product View Offer Button"
        static let badge = "settings-supporter-badge"
        static let restore = "settings-supporter-restore"
        static let retry = "settings-supporter-retry"
        static let notice = "settings-supporter-notice"
        static let footer = "settings-supporter-footer"
    }
    /// `waitUntil` conta consultas, uma a cada 5 ms, e cada leitura da árvore leva perto de 50 ms: isto dá uns 40 s de espera.
    /// Com o Mac ocupado por outras builds, a StoreKit de testes já levou 16 s para responder a uma compra.
    private static let formTimeout = Duration.seconds(4)

    private func general(_ status: AppPurchases) -> some View {
        GeneralSettingsView(loginItem: LoginItemModel(), purchases: status)
    }

    @Test("Clicar no preço compra e troca a oferta pelo selo", arguments: ["claro", "escuro"])
    func buyingFromSettings(appearance: String) async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        let form = OffscreenForm(general(status), dark: appearance == "escuro")
        defer { form.close() }

        await waitUntil("a oferta aparecer", timeout: Self.formTimeout) { form.isReady(ID.buy) }
        #expect(form.shows(ID.restore) && form.shows(ID.footer) && !form.shows(ID.badge) && !form.shows(ID.notice))
        try form.capture("apoio-oferta-\(appearance)")

        try form.press(ID.buy)
        await waitUntil("o selo aparecer", timeout: Self.formTimeout) { form.shows(ID.badge) }
        #expect(!form.shows(ID.buy) && !form.shows(ID.restore) && form.shows(ID.footer))
        try form.capture("apoio-selo-\(appearance)")
    }

    @Test("Sem produto há uma mensagem e nova tentativa, que mostra a oferta quando a loja volta")
    func unavailableProduct() async throws {
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        // A StoreKit guarda na memória o produto que outro teste já carregou; trocar de loja a obriga a buscar de novo.
        session.storefront = "USA"
        let form = OffscreenForm(general(AppPurchases()))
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
        let form = OffscreenForm(general(AppPurchases()))
        defer { form.close() }
        await waitUntil("o botão aparecer", timeout: Self.formTimeout) { form.shows(ID.restore) }
        try form.press(ID.restore)
        await waitUntil("a resposta aparecer", timeout: Self.formTimeout) { form.shows(ID.notice) }
        try form.capture("apoio-nada-a-restaurar")
    }

    @Test("A aba Extensões mostra o pacote e a mesma oferta de apoio", arguments: ["claro", "escuro"])
    func extensionsTab(appearance: String) async throws {
        let form = OffscreenForm(ExtensionsSettingsView(purchases: AppPurchases()), dark: appearance == "escuro")
        defer { form.close() }
        await waitUntil("a oferta aparecer", timeout: Self.formTimeout) { form.isReady(ID.buy) }
        #expect(form.shows("extensions-mathpackage") && form.shows(ID.restore) && form.shows(ID.footer))
        try form.capture("extensoes-\(appearance)")
    }

    @Test("Oferta do MathPackage: clicar no preço compra; restaurar sem compra responde ali mesmo")
    func mathPackageOffer() async throws {
        let status = AppPurchases()
        let form = OffscreenForm(Form { MathPackageSection(purchases: status, isUnlocked: false, canPay: true) }.formStyle(.grouped))
        defer { form.close() }
        await waitUntil("a oferta aparecer", timeout: Self.formTimeout) { form.isReady(ID.buy) }
        try form.press("extensions-mathpackage-restore")
        await waitUntil("a resposta aparecer", timeout: Self.formTimeout) { form.shows("extensions-mathpackage-notice") }
        try form.capture("mathpackage-oferta")

        try form.press(ID.buy)
        await waitUntil("a compra valer", timeout: Self.formTimeout) { status.owns(.mathPackage) }
        #expect(!status.owns(.supporter))
        await waitUntil("a oferta sair", timeout: Self.formTimeout) { !form.shows(ID.buy) }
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
            "A compra aguarda aprovação. A extensão é liberada quando ela for aprovada.", "A extensão não está disponível agora.",
        ] {
            #expect(table[text] != nil, "falta “\(text)” em \(language)")
        }
    }
}
