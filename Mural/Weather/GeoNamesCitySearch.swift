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

/// A lista de cidades carregada. É uma classe para o `GeoNamesCityStore` a segurar sem posse: ela sai da memória com quem a usa.
nonisolated final class GeoNamesCityList: Sendable {
    let cities: [GeoNamesCity]
    init(_ cities: [GeoNamesCity]) { self.cities = cities }
}

/// Lê a lista do bundle uma vez por uso: pedidos simultâneos dividem a leitura, e fechar a folha de busca devolve a memória
/// (cerca de 34 mil cidades).
actor GeoNamesCityStore {
    static let shared = GeoNamesCityStore()

    private weak var list: GeoNamesCityList?
    private var loading: Task<GeoNamesCityList, Never>?

    func load() async -> GeoNamesCityList {
        if let list { return list }
        if let loading { return await loading.value }
        let task = Task { await Self.read() }
        loading = task
        let loaded = await task.value
        list = loaded
        loading = nil
        return loaded
    }

    @concurrent
    private static func read() async -> GeoNamesCityList { GeoNamesCityList(GeoNamesCityIndex.loadBundledCities()) }
}

/// Lê e consulta o índice comprimido `GeoNamesCities.tsv.zlib` embutido no bundle do app.
nonisolated enum GeoNamesCityIndex {
    /// Cidades do recurso do bundle (ordenadas por população decrescente). Demora: quem está no app passa pelo `GeoNamesCityStore`.
    static func loadBundledCities() -> [GeoNamesCity] {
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

    /// Busca cidades por nome, exônimo (ex.: "Londres", "Munique", "Nova York"), região ou país. Aceita também a cidade seguida de
    /// região ou país, com ou sem vírgula ("Springfield, Illinois", "São Paulo, SP", "Cambridge UK").
    /// Como `cities` já vem ordenado por população decrescente, cidades maiores aparecem primeiro dentro de cada faixa de relevância.
    static func search(_ query: String, in cities: [GeoNamesCity], locale: Locale = .current, limit: Int = 25) -> [Match] {
        let parts = query.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let city = parts.first else { return [] }
        let found = search(city: city, places: Array(parts.dropFirst()), in: cities, locale: locale, limit: limit)
        guard found.isEmpty, parts.count == 1 else { return found }
        // Sem vírgula e sem resultado: as últimas palavras podem ser a região ou o país.
        let words = city.split(whereSeparator: \.isWhitespace)
        for count in (1..<max(1, words.count)).reversed() {
            let name = words[..<count].joined(separator: " ")
            let place = words[count...].joined(separator: " ")
            let matches = search(city: name, places: [place], in: cities, locale: locale, limit: limit)
            if !matches.isEmpty { return matches }
        }
        return []
    }

    /// A cidade de um cartão do Tempo com o nome digitado: só vale o nome exato ou o começo dele, a maior primeiro.
    @concurrent
    static func firstCity(named name: String, in list: GeoNamesCityList, locale: Locale = .current) async -> Match? {
        search(name, in: list.cities, locale: locale, limit: 25).first {
            let city = GeoNamesCity.fold(name.split(separator: ",").first.map(String.init) ?? name)
            let found = GeoNamesCity.fold($0.displayName)
            return found.hasPrefix(city) || city.hasPrefix(found)
        }
    }

    /// "Illinois", "IL", "Estados Unidos", "US" ou "UK" valem para a cidade. Com duas letras vale também a sigla da região: a oficial nos
    /// Estados Unidos e no Brasil ("MI" é só Michigan); nos outros países, a primeira letra é a do nome e a segunda aparece depois dela.
    private static func matches(_ place: String, _ city: GeoNamesCity, country: String) -> Bool {
        let code = city.countryCode.lowercased()
        if place == code || (countryNicknames[place] ?? "") == code { return true }
        if place.count == 2, let regions = regionsByCode[code] { return regions[place] == city.foldedRegion }
        if place.count == 2, let first = place.first, let last = place.last {
            return city.foldedRegion.first == first && city.foldedRegion.dropFirst().contains(last)
        }
        return city.foldedRegion.hasPrefix(place) || country.hasPrefix(place)
            || GeoNamesCity.fold(GeoNamesCity.posixLocale.localizedString(forRegionCode: city.countryCode) ?? "").hasPrefix(place)
    }

    /// As siglas oficiais, com o nome da região como está na lista do GeoNames (sem acentos, em minúsculas).
    private static let regionsByCode: [String: [String: String]] = [
        "us": [
            "al": "alabama", "ak": "alaska", "az": "arizona", "ar": "arkansas", "ca": "california", "co": "colorado", "ct": "connecticut",
            "de": "delaware", "dc": "district of columbia", "fl": "florida", "ga": "georgia", "hi": "hawaii", "id": "idaho",
            "il": "illinois", "in": "indiana", "ia": "iowa", "ks": "kansas", "ky": "kentucky", "la": "louisiana", "me": "maine",
            "md": "maryland", "ma": "massachusetts", "mi": "michigan", "mn": "minnesota", "ms": "mississippi", "mo": "missouri",
            "mt": "montana", "ne": "nebraska", "nv": "nevada", "nh": "new hampshire", "nj": "new jersey", "nm": "new mexico",
            "ny": "new york", "nc": "north carolina", "nd": "north dakota", "oh": "ohio", "ok": "oklahoma", "or": "oregon",
            "pa": "pennsylvania", "ri": "rhode island", "sc": "south carolina", "sd": "south dakota", "tn": "tennessee", "tx": "texas",
            "ut": "utah", "vt": "vermont", "va": "virginia", "wa": "washington", "wv": "west virginia", "wi": "wisconsin", "wy": "wyoming",
        ],
        "br": [
            "ac": "acre", "al": "alagoas", "ap": "amapa", "am": "amazonas", "ba": "bahia", "ce": "ceara", "df": "federal district",
            "es": "espirito santo", "go": "goias", "ma": "maranhao", "mt": "mato grosso", "ms": "mato grosso do sul", "mg": "minas gerais",
            "pa": "para", "pb": "paraiba", "pr": "parana", "pe": "pernambuco", "pi": "piaui", "rj": "rio de janeiro",
            "rn": "rio grande do norte", "rs": "rio grande do sul", "ro": "rondonia", "rr": "roraima", "sc": "santa catarina",
            "sp": "sao paulo", "se": "sergipe", "to": "tocantins",
        ],
    ]

    private static let countryNicknames = ["uk": "gb", "usa": "us", "eua": "us", "uae": "ae"]

    private static func search(city trimmed: String, places: [String], in cities: [GeoNamesCity], locale: Locale, limit: Int) -> [Match] {
        guard !trimmed.isEmpty, limit > 0 else { return [] }
        let places = places.map(GeoNamesCity.fold)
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
            // A pessoa já digitou outra letra: a resposta desta busca seria jogada fora.
            if Task.isCancelled { return [] }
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
            } else if !places.isEmpty {
                continue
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
            guard places.allSatisfy({ matches($0, city, country: country.folded) }) else { continue }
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
    /// Fica com quem busca: a folha fechada devolve a memória.
    private var list: GeoNamesCityList?
    private let locale: Locale
    /// Espera curta entre as letras, para não varrer a lista a cada tecla.
    private static let typingDelay: Duration = .milliseconds(120)
    private var entries: [String: PlaceInfo] = [:]
    private var searchTask: Task<Void, Never>?

    init(cities: [GeoNamesCity]? = nil, locale: Locale = .current) {
        list = cities.map(GeoNamesCityList.init)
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
        let locale = self.locale
        searchTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.typingDelay) } catch { return }
            guard let list = await self?.loadedList() else { return }
            let matches = await Self.runSearch(trimmed, in: list, locale: locale)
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

    private func loadedList() async -> GeoNamesCityList {
        if let list { return list }
        let loaded = await GeoNamesCityStore.shared.load()
        list = loaded
        return loaded
    }

    @concurrent
    private nonisolated static func runSearch(
        _ query: String, in list: GeoNamesCityList, locale: Locale
    ) async -> [GeoNamesCityIndex.Match] {
        GeoNamesCityIndex.search(query, in: list.cities, locale: locale)
    }
}
