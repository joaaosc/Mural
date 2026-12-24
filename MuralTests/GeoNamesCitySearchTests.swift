import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Busca offline de cidades GeoNames (CC BY 4.0)")
struct GeoNamesCitySearchTests {
    @Test("O banco compactado do bundle carrega dezenas de milhares de cidades válidas")
    func bundledDatasetLoads() {
        let cities = GeoNamesCityIndex.bundled
        #expect(cities.count > 20_000)
        #expect(cities.allSatisfy { PlaceInfo(latitude: $0.latitude, longitude: $0.longitude).hasValidCoordinates })
    }

    @Test("Busca encontra cidades sem acento e por exônimos nos idiomas do Buvard")
    func searchFindsExonymsAndAccents() throws {
        let ptLocale = Locale(identifier: "pt_BR")
        let sp = try #require(GeoNamesCityIndex.search("sao paulo", locale: ptLocale).first)
        #expect(sp.displayName == "São Paulo" && sp.city.countryCode == "BR")

        let london = try #require(GeoNamesCityIndex.search("Londres", locale: ptLocale).first)
        #expect(london.displayName == "Londres" && london.city.countryCode == "GB")

        let munich = try #require(GeoNamesCityIndex.search("Munique", locale: ptLocale).first)
        #expect(munich.displayName == "Munique" && munich.city.countryCode == "DE")

        let tokyo = try #require(GeoNamesCityIndex.search("Tóquio", locale: ptLocale).first)
        #expect(tokyo.displayName == "Tóquio" && tokyo.city.countryCode == "JP")

        let ny = try #require(GeoNamesCityIndex.search("Nova York", locale: ptLocale).first)
        #expect(ny.displayName == "Nova York" && ny.city.countryCode == "US")
    }

    @Test("Consulta vazia não devolve resultados e o limite é respeitado")
    func emptyAndLimit() {
        #expect(GeoNamesCityIndex.search("   ").isEmpty)
        #expect(GeoNamesCityIndex.search("San", limit: 5).count == 5)
    }

    @MainActor
    @Test("GeoNamesCitySearch resolve instantaneamente sem MapKit e gera draft de Tempo")
    func providerResolvesOffline() async throws {
        let sample = GeoNamesCityIndex.parse(
            tsv: """
                São Paulo\tSão Paulo\tBR\t-23.5475\t-46.6361\tSao Paulo,Sampa
                London\tEngland\tGB\t51.5085\t-0.1257\tLondres
                """)
        let provider = GeoNamesCitySearch(cities: sample, locale: Locale(identifier: "pt_BR"))
        let model = PlaceSearchModel(mode: .city, provider: provider, resolveDelay: .zero)
        model.query = "Londres"
        await waitUntil("resultados da busca offline") { !model.suggestions.isEmpty }
        let first = try #require(model.suggestions.first)
        #expect(first.plainTitle == "Londres")
        await model.select(first.id)?.value
        let draft = try #require(model.draft)
        #expect(draft.app == .weather)
        #expect(draft.place?.name == "Londres")
        #expect(abs((draft.place?.latitude ?? 0) - 51.5085) < 0.01)
    }
}
