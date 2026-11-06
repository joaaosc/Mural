import Foundation
import MuralKit
import Testing

@testable import Mural

@MainActor
@Suite("PlaceSearchModel")
struct PlaceSearchModelTests {
    /// Provedor que responde na hora, para testar o modelo sem MapKit.
    final class Stub: PlaceSearchProviding {
        var onResults: ((Result<[PlaceSuggestion], PlaceSearchFailure>) -> Void)?
        var resolution: Result<PlaceInfo, PlaceSearchFailure> = .success(PlaceInfo(latitude: -23.55, longitude: -46.63, name: "Centro"))
        func update(query: String) {}
        func resolve(_ suggestion: PlaceSuggestion) async -> Result<PlaceInfo, PlaceSearchFailure> { resolution }
    }

    private func suggestion(_ title: String) -> PlaceSuggestion {
        PlaceSuggestion(id: title, title: AttributedString(title), plainTitle: title, subtitle: "São Paulo, SP")
    }

    @Test("sugestões aparecem e escolher resolve o lugar")
    func suggestionsAndSelection() async {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub)
        model.query = "Cen"
        #expect(model.status == .searching)
        stub.onResults?(.success([suggestion("Centro")]))
        #expect(model.suggestions.count == 1)
        #expect(model.status == .idle)
        await model.select("Centro")?.value
        #expect(model.place?.name == "Centro")
        #expect(model.draft?.app == .maps)
        #expect(model.draft?.place?.latitude == -23.55)
    }

    @Test("a URL de cidade classifica para o Tempo com o lugar")
    func cityDraft() {
        let draft = PlaceSearchModel.draft(for: PlaceInfo(latitude: -22.9, longitude: -43.17, name: "Rio de Janeiro"), mode: .city)
        #expect(draft?.app == .weather)
        #expect(draft?.place?.name == "Rio de Janeiro")
        #expect(draft?.title == "Rio de Janeiro")
    }

    @Test("a URL de lugar leva nome e endereço, mesmo com caracteres especiais")
    func placeDraft() {
        let info = PlaceInfo(latitude: -23.5, longitude: -46.6, name: "Café & Cia", address: "Rua A, 10 — São Paulo")
        let draft = PlaceSearchModel.draft(for: info, mode: .place)
        #expect(draft?.app == .maps)
        #expect(draft?.place == info)
    }

    @Test("falha passageira não limpa a lista")
    func throttledKeepsList() {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub)
        model.query = "Cen"
        stub.onResults?(.success([suggestion("Centro")]))
        stub.onResults?(.failure(.busy))
        #expect(model.suggestions.count == 1)
        #expect(model.status == .busy)
        #expect(model.statusMessage != nil)
    }

    @Test("apagar o texto limpa a lista e ignora resposta atrasada")
    func clearingQuery() {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub)
        model.query = "Cen"
        stub.onResults?(.success([suggestion("Centro")]))
        model.query = ""
        stub.onResults?(.success([suggestion("Centro")]))
        #expect(model.suggestions.isEmpty)
        #expect(model.status == .idle)
    }

    @Test("lugar sem coordenada válida não gera cartão")
    func resolveFailureLeavesNoDraft() async {
        let stub = Stub()
        stub.resolution = .failure(.notFound)
        let model = PlaceSearchModel(mode: .place, provider: stub)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        await model.select("Centro")?.value
        #expect(model.draft == nil)
    }

    @Test("o provedor falso devolve sugestões fixas e coordenadas")
    func fakeProvider() async {
        let fake = FakePlaceSearch(mode: .city)
        let model = PlaceSearchModel(mode: .city, provider: fake)
        model.query = "São Paulo"
        #expect(model.suggestions.first?.plainTitle == "São Paulo")
        await model.select(model.suggestions[0].id)?.value
        #expect(model.draft?.title == "São Paulo")
    }
}
