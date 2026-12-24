import Foundation
import MuralKit

/// Índice offline de cidades do mundo a partir do banco GeoNames (`cities15000`, licença CC BY 4.0).
/// Elimina o uso do MapKit na seleção de cidades do Tempo: busca em poucos milissegundos, funciona 100% sem internet
/// e permite guardar e compartilhar as coordenadas da cidade no cartão de Tempo sem restrições do Anexo 6 da Apple.
nonisolated struct GeoNamesCity: Hashable, Sendable {
    let name: String
    let region: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    let aliases: [String]
    /// Chave pré-dobrada (sem acentos e em minúsculas) para busca rápida.
    let foldedName: String
    let foldedAliases: [String]
    let foldedRegion: String

    fileprivate static let posixLocale = Locale(identifier: "en_US_POSIX")

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: posixLocale)
    }
}

/// Carrega e consulta o índice comprimido `GeoNamesCities.tsv.zlib` embutido no bundle do app.
nonisolated enum GeoNamesCityIndex {
    private static let cachedCities: [GeoNamesCity] = loadBundledCities()

    /// Cidades carregadas do recurso do bundle (ordenadas por população decrescente).
    static var bundled: [GeoNamesCity] { cachedCities }

    private static func loadBundledCities() -> [GeoNamesCity] {
        guard let url = Bundle.main.url(forResource: "GeoNamesCities", withExtension: "tsv.zlib"),
            let compressed = try? Data(contentsOf: url)
        else { return [] }
        return decode(compressedZlib: compressed)
    }

    static func decode(compressedZlib data: Data) -> [GeoNamesCity] {
        guard let raw = try? (data as NSData).decompressed(using: .zlib) as Data,
            let text = String(data: raw, encoding: .utf8)
        else { return [] }
        return parse(tsv: text)
    }

    /// Cada linha tem 6 colunas separadas por tabulação: `nome\tregião\tpaís\tlat\tlon\taliases`.
    static func parse(tsv: String) -> [GeoNamesCity] {
        var cities: [GeoNamesCity] = []
        cities.reserveCapacity(35_000)
        tsv.enumerateLines { line, _ in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count >= 5,
                let lat = Double(columns[3]), let lon = Double(columns[4]),
                PlaceInfo(latitude: lat, longitude: lon).hasValidCoordinates
            else { return }
            let name = String(columns[0])
            let region = String(columns[1])
            let countryCode = String(columns[2])
            let aliases: [String] =
                columns.count >= 6 && !columns[5].isEmpty
                ? columns[5].split(separator: ",").map(String.init)
                : []
            cities.append(
                GeoNamesCity(
                    name: name, region: region, countryCode: countryCode, latitude: lat, longitude: lon, aliases: aliases,
                    foldedName: GeoNamesCity.fold(name),
                    foldedAliases: aliases.map(GeoNamesCity.fold),
                    foldedRegion: GeoNamesCity.fold(region)))
        }
        return cities
    }

    /// Resultado de uma consulta no índice offline, com o rótulo principal (nome ou exônimo que casou) e o subtítulo localizado.
    struct Match: Equatable, Sendable {
        let city: GeoNamesCity
        let displayName: String
        let subtitle: String
        let highlightRange: Range<String.Index>?
    }

    /// Busca cidades por nome, exônimo (ex.: "Londres", "Munique", "Nova York"), região ou país.
    /// Como `cities` já vem ordenado por população decrescente, cidades maiores aparecem primeiro dentro de cada faixa de relevância.
    static func search(
        _ query: String, in cities: [GeoNamesCity] = bundled, locale: Locale = .current, limit: Int = 25
    ) -> [Match] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }
        let needle = GeoNamesCity.fold(trimmed)
        guard !needle.isEmpty else { return [] }

        var countryCache: [String: (name: String, folded: String)] = [:]
        func localizedCountry(_ code: String) -> (name: String, folded: String) {
            if let hit = countryCache[code] { return hit }
            let name = locale.localizedString(forRegionCode: code) ?? code
            let pair = (name: name, folded: GeoNamesCity.fold(name))
            countryCache[code] = pair
            return pair
        }

        // 4 baldes de relevância: 0 = nome/alias exato, 1 = prefixo de nome/alias, 2 = contém no nome/alias, 3 = região/país.
        var exact: [Match] = []
        var prefix: [Match] = []
        var contains: [Match] = []
        var context: [Match] = []

        for city in cities {
            if exact.count >= limit { break }
            let rank: Int
            let chosenName: String

            if city.foldedName == needle {
                rank = 0
                chosenName = city.name
            } else if let aliasIndex = city.foldedAliases.firstIndex(of: needle) {
                rank = 0
                chosenName = city.aliases[aliasIndex]
            } else if city.foldedName.hasPrefix(needle) {
                rank = 1
                chosenName = city.name
            } else if let aliasIndex = city.foldedAliases.firstIndex(where: { $0.hasPrefix(needle) }) {
                rank = 1
                chosenName = city.aliases[aliasIndex]
            } else if city.foldedName.contains(needle) {
                rank = 2
                chosenName = city.name
            } else if let aliasIndex = city.foldedAliases.firstIndex(where: { $0.contains(needle) }) {
                rank = 2
                chosenName = city.aliases[aliasIndex]
            } else {
                // Só consulta o nome localizado do país quando ainda há vaga no balde de contexto.
                guard exact.count + prefix.count + contains.count + context.count < limit else { continue }
                let country = localizedCountry(city.countryCode)
                if city.foldedRegion.contains(needle) || country.folded.contains(needle) {
                    rank = 3
                    chosenName = city.name
                } else {
                    continue
                }
            }

            let country = localizedCountry(city.countryCode)
            let subtitle =
                city.region.isEmpty || city.region.caseInsensitiveCompare(chosenName) == .orderedSame
                ? country.name
                : "\(city.region), \(country.name)"
            let highlight = chosenName.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            let match = Match(city: city, displayName: chosenName, subtitle: subtitle, highlightRange: highlight)

            switch rank {
            case 0: exact.append(match)
            case 1: if prefix.count < limit { prefix.append(match) }
            case 2: if contains.count < limit { contains.append(match) }
            default: if context.count < limit { context.append(match) }
            }
        }

        return Array((exact + prefix + contains + context).prefix(limit))
    }
}

/// Provedor offline de busca de cidades para o cartão do Tempo (GeoNames CC BY 4.0, sem MapKit).
@MainActor
final class GeoNamesCitySearch: PlaceSearchProviding {
    var onResults: ((Result<[PlaceSuggestion], PlaceSearchFailure>) -> Void)?
    private let cities: [GeoNamesCity]?
    private let locale: Locale
    private var entries: [String: PlaceInfo] = [:]
    private var searchTask: Task<Void, Never>?

    init(cities: [GeoNamesCity]? = nil, locale: Locale = .current) {
        self.cities = cities
        self.locale = locale
    }

    isolated deinit {
        searchTask?.cancel()
    }

    func update(query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            entries = [:]
            onResults?(.success([]))
            return
        }
        let source = cities
        let locale = self.locale
        searchTask = Task { [weak self] in
            let matches = await Self.runSearch(trimmed, in: source, locale: locale)
            guard !Task.isCancelled, let self else { return }
            var map: [String: PlaceInfo] = [:]
            let suggestions = matches.enumerated().map { index, match -> PlaceSuggestion in
                let id = "gn-\(index)-\(match.city.countryCode)-\(match.city.latitude)-\(match.city.longitude)"
                var attributed = AttributedString(match.displayName)
                if let range = match.highlightRange, let marked = Range(range, in: attributed) {
                    attributed[marked].inlinePresentationIntent = .stronglyEmphasized
                }
                map[id] = PlaceInfo(latitude: match.city.latitude, longitude: match.city.longitude, name: match.displayName)
                return PlaceSuggestion(id: id, title: attributed, plainTitle: match.displayName, subtitle: match.subtitle)
            }
            self.entries = map
            self.onResults?(.success(suggestions))
        }
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> Result<MapResolution, PlaceSearchFailure> {
        guard let place = entries[suggestion.id] else { return .failure(.notFound) }
        return .success(MapResolution(place: place, placeID: nil))
    }

    @concurrent
    private nonisolated static func runSearch(
        _ query: String, in cities: [GeoNamesCity]?, locale: Locale
    ) async -> [GeoNamesCityIndex.Match] {
        GeoNamesCityIndex.search(query, in: cities ?? GeoNamesCityIndex.bundled, locale: locale)
    }
}
