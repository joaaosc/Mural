import Foundation
import MapKit
import MuralKit
import Observation

/// Uma sugestão da busca. Tipo próprio: `MKLocalSearchCompletion` não é `Sendable` e fica guardada no provedor real.
struct PlaceSuggestion: Identifiable, Hashable, Sendable {
    let id: String
    let title: AttributedString
    let plainTitle: String
    let subtitle: String
}

enum PlaceSearchFailure: Error, Equatable {
    /// O Mapas limitou os pedidos: passageiro, a lista atual continua valendo.
    case busy
    case notFound
    case failed
}

/// De onde vêm as sugestões e a resolução de uma delas. Real: MapKit; falso: sugestões fixas dos testes de interface.
@MainActor
protocol PlaceSearchProviding: AnyObject {
    /// Chamado a cada resposta do completer (no ator principal).
    var onResults: ((Result<[PlaceSuggestion], PlaceSearchFailure>) -> Void)? { get set }
    func update(query: String)
    func resolve(_ suggestion: PlaceSuggestion) async -> Result<PlaceInfo, PlaceSearchFailure>
}

/// Estado da folha de busca de lugar (Mapas) e de cidade (Tempo).
@MainActor @Observable
final class PlaceSearchModel {
    enum Mode { case place, city }
    enum Status: Equatable { case idle, searching, noResults, busy, failed }

    let mode: Mode
    var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    var selectedID: PlaceSuggestion.ID? {
        didSet { if selectedID != oldValue { startResolving() } }
    }
    private(set) var suggestions: [PlaceSuggestion] = []
    private(set) var place: PlaceInfo?
    private(set) var status: Status = .idle
    /// Falha ao resolver a sugestão escolhida (a lista não muda).
    private(set) var resolveStatus: Status = .idle

    @ObservationIgnored private let provider: any PlaceSearchProviding
    @ObservationIgnored private var resolveTask: Task<Void, Never>?

    init(mode: Mode, provider: (any PlaceSearchProviding)? = nil) {
        self.mode = mode
        self.provider = provider ?? PlaceSearchModel.makeProvider(mode: mode)
        self.provider.onResults = { [weak self] in self?.received($0) }
    }

    var selected: PlaceSuggestion? { suggestions.first { $0.id == selectedID } }

    /// O cartão que a escolha gera. A URL passa pelo classificador, como se a pessoa tivesse colado o link do app.
    var draft: AppLinkDraft? {
        guard let place else { return nil }
        let name = place.name ?? selected?.plainTitle
        var info = place
        info.name = name
        return Self.draft(for: info, mode: mode)
    }

    static func draft(for place: PlaceInfo, mode: Mode) -> AppLinkDraft? {
        var components: URLComponents?
        var items: [URLQueryItem]
        switch mode {
        case .place:
            components = URLComponents(string: "https://maps.apple.com/place")
            items = [URLQueryItem(name: "coordinate", value: "\(place.latitude),\(place.longitude)")]
            if let name = place.name { items.append(URLQueryItem(name: "name", value: name)) }
            if let address = place.address { items.append(URLQueryItem(name: "address", value: address)) }
        case .city:
            components = URLComponents(string: "weather://")
            items = [URLQueryItem(name: "lat", value: "\(place.latitude)"), URLQueryItem(name: "lng", value: "\(place.longitude)")]
            if let name = place.name { items.append(URLQueryItem(name: "city", value: name)) }
        }
        components?.queryItems = items
        guard let url = components?.url, let draft = AppLinkClassifier.classify(url) else { return nil }
        return draft.app == (mode == .place ? .maps : .weather) ? draft : nil
    }

    /// Escolhe uma sugestão e devolve a tarefa que resolve o lugar (duplo clique e Return esperam por ela).
    @discardableResult
    func select(_ id: PlaceSuggestion.ID) -> Task<Void, Never>? {
        selectedID = id
        return resolveTask
    }

    /// Return no campo sem escolha: vale a primeira sugestão.
    func selectFirstIfNeeded() -> Task<Void, Never>? {
        if selectedID == nil, let first = suggestions.first { return select(first.id) }
        return resolveTask
    }

    private func queryChanged() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        provider.update(query: trimmed)
        if trimmed.isEmpty {
            suggestions = []
            status = .idle
        } else {
            status = .searching
        }
    }

    private func received(_ result: Result<[PlaceSuggestion], PlaceSearchFailure>) {
        // Resposta atrasada de uma busca que a pessoa já apagou.
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        switch result {
        case .success(let list):
            suggestions = list
            status = list.isEmpty ? .noResults : .idle
            // A escolha some quando a lista nova não a traz mais.
            if let selectedID, !list.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
        case .failure(let failure):
            // Falha passageira não limpa a lista: a pessoa ainda pode escolher o que já estava na tela.
            status = failure == .busy ? .busy : .failed
        }
    }

    private func startResolving() {
        resolveTask?.cancel()
        place = nil
        resolveStatus = .idle
        guard let suggestion = selected else { return }
        resolveTask = Task { [provider] in
            let result = await provider.resolve(suggestion)
            guard !Task.isCancelled, selectedID == suggestion.id else { return }
            switch result {
            case .success(let info): place = info
            case .failure(let failure): resolveStatus = failure == .busy ? .busy : .failed
            }
        }
    }

    private static func makeProvider(mode: Mode) -> any PlaceSearchProviding {
        LaunchConfiguration.isUITesting ? FakePlaceSearch(mode: mode) : MapKitPlaceSearch(mode: mode)
    }

    var statusMessage: String? {
        let failed = status == .busy || resolveStatus == .busy
        if failed { return "O Mapas está ocupado; tente de novo em instantes." }
        if status == .failed || resolveStatus == .failed { return "Não foi possível buscar agora." }
        return nil
    }
}

/// Sugestões fixas de São Paulo e do Rio para os testes de interface.
@MainActor
final class FakePlaceSearch: PlaceSearchProviding {
    var onResults: ((Result<[PlaceSuggestion], PlaceSearchFailure>) -> Void)?
    private let entries: [(title: String, subtitle: String, place: PlaceInfo)]

    init(mode: PlaceSearchModel.Mode) {
        switch mode {
        case .place:
            entries = [
                ("Centro", "São Paulo, SP", PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "Centro", address: "São Paulo, SP")),
                (
                    "Avenida Paulista", "São Paulo, SP",
                    PlaceInfo(latitude: -23.5614, longitude: -46.6559, name: "Avenida Paulista", address: "São Paulo, SP")
                ),
            ]
        case .city:
            entries = [
                ("São Paulo", "SP, Brasil", PlaceInfo(latitude: -23.5505, longitude: -46.6333, name: "São Paulo")),
                ("Rio de Janeiro", "RJ, Brasil", PlaceInfo(latitude: -22.9068, longitude: -43.1729, name: "Rio de Janeiro")),
            ]
        }
    }

    func update(query: String) {
        let list =
            query.isEmpty
            ? []
            : entries.enumerated().map {
                PlaceSuggestion(
                    id: "fake-\($0.offset)", title: AttributedString($0.element.title), plainTitle: $0.element.title,
                    subtitle: $0.element.subtitle)
            }
        onResults?(.success(list))
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> Result<PlaceInfo, PlaceSearchFailure> {
        guard let index = Int(suggestion.id.dropFirst(5)), entries.indices.contains(index) else { return .failure(.notFound) }
        return .success(entries[index].place)
    }
}

/// O MapKit de verdade: `MKLocalSearchCompleter` para as sugestões e `MKLocalSearch` para o lugar escolhido. As
/// `MKLocalSearchCompletion` (não `Sendable`) nunca saem do ator principal.
@MainActor
final class MapKitPlaceSearch: NSObject, PlaceSearchProviding {
    var onResults: ((Result<[PlaceSuggestion], PlaceSearchFailure>) -> Void)?
    private let completer = MKLocalSearchCompleter()
    private var completions: [String: MKLocalSearchCompletion] = [:]

    init(mode: PlaceSearchModel.Mode) {
        super.init()
        switch mode {
        case .place:
            completer.resultTypes = [.address, .pointOfInterest]
        case .city:
            completer.resultTypes = [.address]
            completer.addressFilter = MKAddressFilter(including: [.locality])
        }
        completer.delegate = self
    }

    func update(query: String) {
        completer.queryFragment = query
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> Result<PlaceInfo, PlaceSearchFailure> {
        guard let completion = completions[suggestion.id] else { return .failure(.notFound) }
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
        return await withCheckedContinuation { continuation in
            search.start { response, error in
                if let place = response?.mapItems.first.flatMap({ MapKitLookup.resolution(from: $0) })?.place {
                    continuation.resume(returning: .success(place))
                } else {
                    continuation.resume(returning: .failure(Self.failure(for: error)))
                }
            }
        }
    }

    nonisolated private static func failure(for error: Error?) -> PlaceSearchFailure {
        guard let code = (error as? MKError)?.code else { return error == nil ? .notFound : .failed }
        switch code {
        case .loadingThrottled: return .busy
        case .placemarkNotFound: return .notFound
        default: return .failed
        }
    }

    private static func suggestion(_ completion: MKLocalSearchCompletion, index: Int) -> PlaceSuggestion {
        var title = AttributedString(completion.title)
        for value in completion.titleHighlightRanges {
            if let range = Range(value.rangeValue, in: completion.title), let marked = Range(range, in: title) {
                title[marked].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return PlaceSuggestion(
            id: "\(index)|\(completion.title)|\(completion.subtitle)", title: title, plainTitle: completion.title,
            subtitle: completion.subtitle)
    }
}

extension MapKitPlaceSearch: @MainActor MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        var map: [String: MKLocalSearchCompletion] = [:]
        let list = completer.results.enumerated().map { index, completion in
            let item = Self.suggestion(completion, index: index)
            map[item.id] = completion
            return item
        }
        completions = map
        onResults?(.success(list))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        onResults?(.failure(Self.failure(for: error) == .busy ? .busy : .failed))
    }
}
