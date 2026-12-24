import Foundation
import MuralEditorKit
import MusicKit
import Testing

@testable import Mural

@Suite("Busca do catálogo do Apple Music")
struct MusicCatalogSearchTests {
    @Test("Repete só com faixas se a resposta mista não decodificar e respeita falhas de autorização")
    @MainActor
    func fallback() async throws {
        var requests: [Bool] = []
        let found = try await MusicCatalogSearch.withSongFallback { songsOnly in
            requests.append(songsOnly)
            guard songsOnly else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "album")) }
            return ["Faixa"]
        }
        #expect(requests == [false, true])
        #expect(found == ["Faixa"])
        requests.removeAll()
        do {
            try await MusicCatalogSearch.withSongFallback { songsOnly in
                requests.append(songsOnly)
                throw MusicTokenRequestError.permissionDenied
            }
            Issue.record("A falha de autorização deveria chegar ao editor")
        } catch MusicTokenRequestError.permissionDenied {}
        #expect(requests == [false])
    }

    @Test("Só identifica loja indisponível para erro explícito do parâmetro storefront (400/404), sem confundir 403 ou 451")
    func storefrontUnavailableHTTPClassification() {
        #expect(MusicCatalogSearch.isStorefrontUnavailable(status: 400, storefrontParameter: true))
        #expect(MusicCatalogSearch.isStorefrontUnavailable(status: 404, storefrontParameter: true))
        // HTTP 403 pode indicar autenticação/privacidade; HTTP 451 pode restringir um único item, não o serviço inteiro.
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 403, storefrontParameter: true))
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 451, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 451, storefrontParameter: true))
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 400, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 404, storefrontParameter: false))
        #expect(!MusicCatalogSearch.isStorefrontUnavailable(status: 503, storefrontParameter: true))
    }

    @Test("Identifica código de país válido da loja")
    func storefrontCountryCodeValidation() {
        #expect(MusicCatalogSearch.isStorefrontAvailable(countryCode: "br"))
        #expect(MusicCatalogSearch.isStorefrontAvailable(countryCode: "us"))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: nil))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: ""))
        #expect(!MusicCatalogSearch.isStorefrontAvailable(countryCode: "   "))
    }

    @Test("Não confunde falha de rede, cancelamento nem erro de token com indisponibilidade regional")
    func regionUnavailableErrorClassification() {
        #expect(MusicCatalogSearch.isRegionUnavailable(EditorMusicSearchError.regionUnavailable))
        #expect(!MusicCatalogSearch.isRegionUnavailable(URLError(.notConnectedToInternet)))
        #expect(!MusicCatalogSearch.isRegionUnavailable(CancellationError()))
        #expect(!MusicCatalogSearch.isRegionUnavailable(MusicTokenRequestError.permissionDenied))
        #expect(!MusicCatalogSearch.isRegionUnavailable(MusicTokenRequestError.userNotSignedIn))
    }

    @Test("Distingue falhas de token do app, entrada na conta e aceite de privacidade")
    func tokenFailureClassification() {
        #expect(MusicCatalogSearch.tokenFailure(.developerTokenRequestFailed) == .appAuthorizationFailed)
        #expect(MusicCatalogSearch.tokenFailure(.userNotSignedIn) == .accountSignInRequired)
        #expect(MusicCatalogSearch.tokenFailure(.privacyAcknowledgementRequired) == .accountPrivacyAcknowledgementRequired)
        #expect(MusicCatalogSearch.tokenFailure(.userTokenRequestFailed) == nil)
        #expect(MusicCatalogSearch.tokenFailure(.permissionDenied) == nil)
    }
}
