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

    @Test("O ID da busca identifica o lugar no link sem persistir endereço, coordenadas ou nome do MapKit")
    func identifiedPlace() async throws {
        let stub = Stub()
        let place = PlaceInfo(latitude: 11, longitude: 22, name: "Praça", address: "Rua Teste")
        stub.resolution = .success(MapResolution(place: place, placeID: "I123"))
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "Pra"
        stub.onResults?(.success([suggestion("Praça")]))
        await model.select("Praça")?.value
        let draft = try #require(model.draft)
        let snapshot = draft.snapshot
        #expect(snapshot.url.absoluteString == "https://maps.apple.com/place?place-id=I123")
        #expect(snapshot.place == nil && snapshot.subtitle == nil)
        #expect(snapshot.map == AppLinkMap(origin: .applePlaceID, placeID: "I123"))
        #expect(!draft.titleSetByUser && draft.title == "Mapas")
        let reopened = try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(reopened == snapshot)
        #expect(reopened.place == nil)
        model.customTitle = "Almoço dia 2"
        model.personalNote = "Reservar às 13h"
        let authored = try #require(model.draft)
        #expect(authored.title == "Almoço dia 2" && authored.titleSetByUser && authored.caption == "Reservar às 13h")
        model.query = ""
        #expect(model.draft == nil)
    }

    @Test("sugestões aparecem e escolher resolve o lugar; sem Place ID exige referência confirmada pela pessoa")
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
        #expect(model.requiresManualReference)
        // Pré-preenche só o que a pessoa digitou (nunca o endereço do MapKit).
        #expect(model.manualReference == "Cen")
        #expect(model.showsShortReferenceWarning)
        model.manualReference = "Rua Augusta, 1500 — São Paulo"
        #expect(!model.showsShortReferenceWarning)
        #expect(model.draft?.app == .maps)
        #expect(model.draft?.place == nil)
        #expect(model.draft?.map == AppLinkMap(origin: .userProvided))
        #expect(model.draft?.url.absoluteString.contains("Rua%20Augusta") == true)
    }

    @Test("Modo manual offline cria lugar .userProvided sem consultar o MapKit")
    func manualOfflineEntry() throws {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.isManualEntry = true
        #expect(model.draft == nil)
        model.customTitle = "Hotel em Quioto"
        model.manualReference = "Nakagyo Ward, Kyoto"
        model.personalNote = "Check-in 15h"
        let draft = try #require(model.draft)
        #expect(draft.app == .maps && draft.title == "Hotel em Quioto" && draft.titleSetByUser)
        #expect(draft.caption == "Check-in 15h")
        #expect(draft.place == nil && draft.subtitle == nil)
        #expect(draft.map == AppLinkMap(origin: .userProvided))
        #expect(draft.url.absoluteString == "https://maps.apple.com/?q=Nakagyo%20Ward,%20Kyoto")
    }

    @Test("Usar o que digitei copia apenas o texto da busca, nunca o nome do MKMapItem")
    func useTypedQueryAsTitle() async {
        let stub = Stub()
        stub.resolution = .success(
            MapResolution(place: PlaceInfo(latitude: 1, longitude: 2, name: "Nome Oficial MapKit"), placeID: "I99"))
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "Meu café favorito"
        stub.onResults?(.success([suggestion("Nome Oficial MapKit")]))
        await model.select("Nome Oficial MapKit")?.value
        model.useTypedQueryAsTitle()
        #expect(model.customTitle == "Meu café favorito")
    }

    @Test("a URL de cidade classifica para o Tempo com o lugar")
    func cityDraft() {
        let draft = PlaceSearchModel.cityDraft(for: PlaceInfo(latitude: -22.9, longitude: -43.17, name: "Rio de Janeiro"))
        #expect(draft?.app == .weather)
        #expect(draft?.place?.name == "Rio de Janeiro")
        #expect(draft?.title == "Rio de Janeiro")
    }

    @Test("Referência do lugar sem identificador acompanha a busca nova, menos quando a pessoa a editou")
    func manualReferenceFollowsNewSearch() async {
        let stub = Stub()
        let model = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        model.query = "Rua A, 10"
        stub.onResults?(.success([suggestion("A")]))
        await model.select("A")?.value
        #expect(model.manualReference == "Rua A, 10")
        model.query = "Rua B, 20"
        stub.onResults?(.success([suggestion("B")]))
        await model.select("B")?.value
        #expect(model.manualReference == "Rua B, 20")
        model.manualReference = "Casa da Ana"
        model.query = "Rua C, 30"
        stub.onResults?(.success([suggestion("C")]))
        await model.select("C")?.value
        #expect(model.manualReference == "Casa da Ana")
    }

    @Test("No modo manual o lugar escolhido antes na busca não acompanha o cartão")
    func manualEntryHasNoLivePlace() async {
        let stub = Stub()
        let searched = PlaceSearchModel(mode: .place, provider: stub, resolveDelay: .zero)
        searched.query = "x"
        stub.onResults?(.success([suggestion("Centro")]))
        await searched.select("Centro")?.value
        #expect(searched.liveResolution != nil)
        searched.isManualEntry = true
        #expect(searched.liveResolution == nil)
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
        let plus = PlaceSearchModel.cityURL(for: PlaceInfo(latitude: -23.5, longitude: -46.6, name: "Rua + 1"))
        #expect(plus?.absoluteString.contains("city=Rua%20%2B%201") == true)
        let amp = PlaceSearchModel.cityURL(for: PlaceInfo(latitude: -23.5, longitude: -46.6, name: "São João & Cia"))
        #expect(amp?.absoluteString.contains("city=S%C3%A3o%20Jo%C3%A3o%20%26%20Cia") == true)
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
