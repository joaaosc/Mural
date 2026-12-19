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
        var resolution: Result<MapResolution, PlaceSearchFailure>?
        /// Atraso por título, para forçar respostas fora de ordem.
        var delays: [String: Duration] = [:]
        var answersImmediately = false
        func update(query: String) {
            if answersImmediately { onResults?(.success([PlaceSuggestion(id: "A", title: "A", plainTitle: "A", subtitle: "")])) }
        }
        func resolve(_ suggestion: PlaceSuggestion) async -> Result<MapResolution, PlaceSearchFailure> {
            if let delay = delays[suggestion.id] { try? await Task.sleep(for: delay) }
            return resolution ?? .success(MapResolution(place: PlaceInfo(latitude: -23.55, longitude: -46.63, name: suggestion.plainTitle)))
        }
    }

    private func suggestion(_ title: String) -> PlaceSuggestion {
        PlaceSuggestion(id: title, title: AttributedString(title), plainTitle: title, subtitle: "São Paulo, SP")
    }

    @Test("O ID da busca identifica o lugar no link sem expor endereço ou coordenadas")
    func identifiedPlace() async throws {
        let stub = Stub()
        let place = PlaceInfo(latitude: 11, longitude: 22, name: "Praça", address: "Rua Teste")
        stub.resolution = .success(MapResolution(place: place, placeID: "I123"))
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "Pra"
        stub.onResults?(.success([suggestion("Praça")]))
        await model.select("Praça")?.value
        let snapshot = try #require(model.draft?.snapshot)
        #expect(snapshot.url.absoluteString == "https://maps.apple.com/place?place-id=I123")
        let reopened = try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(reopened == snapshot)
        #expect(reopened.place == place)
        model.query = ""
        #expect(model.draft == nil)
    }

    @Test("sugestões aparecem e escolher resolve o lugar")
    func suggestionsAndSelection() async {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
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
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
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
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "Cen"
        stub.onResults?(.success([suggestion("Centro")]))
        model.query = ""
        stub.onResults?(.success([suggestion("Centro")]))
        #expect(model.suggestions.isEmpty)
        #expect(model.status == .idle)
    }

    @Test("lugar sem coordenada válida não gera cartão")
    func notFoundLeavesNoDraftAndExplains() async {
        let stub = Stub()
        stub.resolution = .failure(.notFound)
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        await model.select("Centro")?.value
        #expect(model.draft == nil)
        #expect(model.statusMessage == "Este lugar não foi encontrado.")
    }

    @Test("troca rápida de seleção: vale a última, mesmo com a primeira respondendo depois")
    func fastSelectionSwitch() async {
        let stub = Stub()
        stub.delays["A"] = .milliseconds(150)
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("A"), suggestion("B")]))
        model.select("A")
        await model.select("B")?.value
        try? await Task.sleep(for: .milliseconds(250))
        #expect(model.place?.name == "B")
    }

    @Test("falha passageira e nova tentativa ao escolher de novo")
    func retryAfterTransientFailure() async {
        let stub = Stub()
        stub.resolution = .failure(.failed)
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        await model.select("Centro")?.value
        #expect(model.place == nil)
        #expect(model.statusMessage == "Não foi possível buscar agora.")
        stub.resolution = nil
        await model.select("Centro")?.value
        #expect(model.place?.name == "Centro")
        #expect(model.statusMessage == nil)
    }

    @Test("Return sem escolha só seleciona a primeira; o segundo adiciona")
    func returnSelectsThenAdds() async {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        #expect(!model.returnPressed())
        #expect(model.selectedID == "Centro")
        await model.select("Centro")?.value
        #expect(model.returnPressed())
    }

    @Test("Return durante a busca não seleciona sugestão velha")
    func returnWhileSearchingDoesNothing() {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        model.query = "xy"
        #expect(!model.returnPressed())
        #expect(model.selectedID == nil)
    }

    @Test("campo vazio zera a seleção e o lugar")
    func emptyQueryClearsSelection() async {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        await model.select("Centro")?.value
        model.query = ""
        #expect(model.selectedID == nil)
        #expect(model.place == nil)
    }

    @Test("provedor síncrono não deixa o status preso em buscando")
    func synchronousProviderStatus() {
        let stub = Stub()
        stub.answersImmediately = true
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "x"
        #expect(model.status == .idle)
        #expect(model.suggestions.count == 1)
    }

    @Test("a URL final codifica o + e o &")
    func finalURLString() {
        let plus = PlaceSearchModel.url(for: PlaceInfo(latitude: -23.5, longitude: -46.6, name: "Rua + 1"), mode: .place)
        #expect(plus?.absoluteString.contains("name=Rua%20%2B%201") == true)
        let amp = PlaceSearchModel.url(for: PlaceInfo(latitude: -23.5, longitude: -46.6, name: "São João & Cia"), mode: .place)
        #expect(amp?.absoluteString.contains("name=S%C3%A3o%20Jo%C3%A3o%20%26%20Cia") == true)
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
