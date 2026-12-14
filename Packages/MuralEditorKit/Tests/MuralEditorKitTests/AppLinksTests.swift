import Foundation
import Testing

@testable import MuralEditorKit

@Suite("Endereços do site")
struct AppLinksTests {
    // Não reprova a base provisória de propósito: quem a barra é o conferidor do pacote de loja, e a `main` não pode ficar
    // vermelha enquanto o site não é publicado.
    @Test("Política e suporte são https, do mesmo site, em suas pastas")
    func addressesShareTheSiteAndEndInTheirFolders() {
        let policy = AppLinks.privacyPolicy
        let support = AppLinks.support
        #expect(policy.scheme == "https")
        #expect(support.scheme == "https")
        #expect(policy.host() != nil)
        #expect(policy.host() == support.host())
        let pages = AppLinks.links(for: Bundle.main.preferredLocalizations.first ?? "pt-BR")
        #expect(policy == pages.privacy)
        #expect(support == pages.support)
    }

    @Test(
        "As rotas acompanham o idioma do app e preservam a pasta base",
        arguments: [
            ("pt-BR", "privacidade/", "suporte/"),
            ("en-US", "en/privacy/", "en/support/"),
            ("es", "es/privacidad/", "es/soporte/"),
            ("de", "de/datenschutz/", "de/support/"),
            ("fr-CA", "fr/confidentialite/", "fr/assistance/"),
            ("ja", "privacidade/", "suporte/"),
        ])
    func localizedPages(language: String, privacy: String, support: String) {
        let pages = AppLinks.links(for: language)
        #expect(pages.privacy.absoluteString == AppLinks.site.absoluteString + privacy)
        #expect(pages.support.absoluteString == AppLinks.site.absoluteString + support)
    }
}
