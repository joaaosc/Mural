import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Busca offline de cidades GeoNames (CC BY 4.0)")
struct GeoNamesCitySearchTests {
    private static let bundled = GeoNamesCityIndex.loadBundledCities()

    @Test("O banco compactado do bundle carrega dezenas de milhares de cidades válidas")
    func bundledDatasetLoads() {
        let cities = Self.bundled
        #expect(cities.count > 20_000)
        #expect(cities.allSatisfy { PlaceInfo(latitude: $0.latitude, longitude: $0.longitude).hasValidCoordinates })
    }

    @Test("Busca encontra cidades sem acento e por exônimos nos idiomas do Buvard")
    func searchFindsExonymsAndAccents() throws {
        let ptLocale = Locale(identifier: "pt_BR")
        let sp = try #require(GeoNamesCityIndex.search("sao paulo", in: Self.bundled, locale: ptLocale).first)
        #expect(sp.displayName == "São Paulo" && sp.city.countryCode == "BR")

        let london = try #require(GeoNamesCityIndex.search("Londres", in: Self.bundled, locale: ptLocale).first)
        #expect(london.displayName == "Londres" && london.city.countryCode == "GB")

        let munich = try #require(GeoNamesCityIndex.search("Munique", in: Self.bundled, locale: ptLocale).first)
        #expect(munich.displayName == "Munique" && munich.city.countryCode == "DE")

        let tokyo = try #require(GeoNamesCityIndex.search("Tóquio", in: Self.bundled, locale: ptLocale).first)
        #expect(tokyo.displayName == "Tóquio" && tokyo.city.countryCode == "JP")

        let ny = try #require(GeoNamesCityIndex.search("Nova York", in: Self.bundled, locale: ptLocale).first)
        #expect(ny.displayName == "Nova York" && ny.city.countryCode == "US")
    }

    @Test("Consulta vazia não devolve resultados e o limite é respeitado")
    func emptyAndLimit() {
        #expect(GeoNamesCityIndex.search("   ", in: Self.bundled).isEmpty)
        #expect(GeoNamesCityIndex.search("San", in: Self.bundled, limit: 5).count == 5)
    }

    @Test(
        "Cidade seguida de região ou país, com ou sem vírgula",
        arguments: [
            ("Springfield, Illinois", "Illinois", "US"), ("Springfield, IL", "Illinois", "US"),
            ("São Paulo, SP", "São Paulo", "BR"), ("Cambridge UK", "England", "GB"), ("Cambridge, Reino Unido", "England", "GB"),
            ("Paris, Texas", "Texas", "US"), ("Portland, TX, EUA", "Texas", "US"),
        ])
    func cityWithRegionOrCountry(query: String, region: String, country: String) throws {
        let first = try #require(GeoNamesCityIndex.search(query, in: Self.bundled, locale: Locale(identifier: "pt_BR")).first)
        #expect(first.city.region == region && first.city.countryCode == country)
    }

    @Test(
        "A sigla de duas letras é a oficial do estado, nos Estados Unidos e no Brasil",
        arguments: [
            ("Lansing, MI", "Michigan"), ("Jackson, MS", "Mississippi"), ("Springfield, MO", "Missouri"), ("Rochester, MN", "Minnesota"),
            ("Anchorage, AK", "Alaska"), ("Belém, PA", "Pará"), ("Curitiba, PR", "Paraná"), ("São Luís, MA", "Maranhão"),
            ("Brasília, DF", "Federal District"),
        ])
    func officialRegionCodes(query: String, region: String) {
        let found = GeoNamesCityIndex.search(query, in: Self.bundled, locale: Locale(identifier: "pt_BR"))
        #expect(!found.isEmpty && found.allSatisfy { $0.city.region == region })
    }

    @Test("Região que não existe para a cidade não devolve outra cidade")
    func cityWithWrongRegion() {
        #expect(GeoNamesCityIndex.search("Springfield, Bahia", in: Self.bundled, locale: Locale(identifier: "pt_BR")).isEmpty)
    }

    @Test("Cartão do Tempo com a cidade digitada acha o lugar na lista do app")
    func firstCityNamed() async throws {
        let list = GeoNamesCityList(Self.bundled)
        let rio = try #require(await GeoNamesCityIndex.firstCity(named: "Rio de Janeiro", in: list))
        #expect(abs(rio.city.latitude + 22.9) < 0.1 && rio.city.countryCode == "BR")
        #expect(await GeoNamesCityIndex.firstCity(named: "Xyzzyplugh", in: list) == nil)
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
