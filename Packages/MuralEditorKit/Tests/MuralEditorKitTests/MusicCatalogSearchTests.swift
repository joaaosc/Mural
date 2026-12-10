import Foundation
import Testing

@testable import MuralEditorKit

@Suite("Busca do catálogo do Apple Music")
struct MusicCatalogSearchTests {
    @Test("Identifica indisponibilidade regional pelo status HTTP e pelo parâmetro storefront")
    func regionUnavailableHTTPClassification() {
        #expect(MusicCatalogSearch.isRegionUnavailable(status: 451, storefrontParameter: false))
        #expect(MusicCatalogSearch.isRegionUnavailable(status: 400, storefrontParameter: true))
        #expect(MusicCatalogSearch.isRegionUnavailable(status: 403, storefrontParameter: true))
        #expect(MusicCatalogSearch.isRegionUnavailable(status: 404, storefrontParameter: true))
        #expect(!MusicCatalogSearch.isRegionUnavailable(status: 400, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isRegionUnavailable(status: 403, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isRegionUnavailable(status: 404, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isRegionUnavailable(status: 503, storefrontParameter: true))
    }

    @Test("Identifica código de país válido da loja")
    func storefrontCountryCodeValidation() {
        #expect(MusicCatalogSearch.isStorefrontAvailable(countryCode: "br"))
        #expect(MusicCatalogSearch.isStorefrontAvailable(countryCode: "us"))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: nil))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: ""))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: "   "))
    }

    @Test("Não confunde falha de rede nem cancelamento com indisponibilidade regional")
    func regionUnavailableErrorClassification() {
        #expect(MusicCatalogSearch.isRegionUnavailable(EditorMusicSearchError.regionUnavailable))
        #expect(!MusicCatalogSearch.isRegionUnavailable(URLError(.notConnectedToInternet)))
        #expect(!MusicCatalogSearch.isRegionUnavailable(CancellationError()))
    }
}
