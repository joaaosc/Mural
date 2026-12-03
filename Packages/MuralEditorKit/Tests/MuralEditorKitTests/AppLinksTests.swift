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
        #expect(policy.absoluteString.hasSuffix("/privacidade/"))
        #expect(support.absoluteString.hasSuffix("/suporte/"))
    }
}
