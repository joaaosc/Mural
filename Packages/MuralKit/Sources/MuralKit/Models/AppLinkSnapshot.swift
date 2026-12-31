import Foundation

/// O app da Apple que um cartão de app abre. O `rawValue` é contrato (está nos murais e no iCloud): nunca renomear. Um caso novo
/// exige subir o formato (`Board.currentFormatVersion`): uma build anterior não lê o cartão com um app que não conhece.
public enum AppLinkApp: String, Codable, Sendable, CaseIterable, Identifiable {
    case notes, shortcuts, maps, calendar, weather, books

    public var id: String { rawValue }

    /// Símbolo do app nos cartões, na barra e no desenho do mural para o Finder.
    public var symbol: String {
        switch self {
        case .notes: "text.pad.header"
        case .shortcuts: "square.2.layers.3d"
        case .maps: "map"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .books: "books.vertical"
        }
    }

    /// Nome no idioma do app, reserva para a busca e para quando não há o nome localizado do sistema.
    public var displayName: String {
        switch self {
        case .notes:
            String(localized: "Notas", bundle: #bundle, comment: "Nome do app Notas da Apple. Use o nome oficial do app no seu idioma.")
        case .shortcuts:
            String(localized: "Atalhos", bundle: #bundle, comment: "Nome do app Atalhos da Apple. Use o nome oficial do app no seu idioma.")
        case .maps:
            String(localized: "Mapas", bundle: #bundle, comment: "Nome do app Mapas da Apple. Use o nome oficial do app no seu idioma.")
        case .calendar:
            String(
                localized: "Calendário", bundle: #bundle,
                comment: "Nome do app Calendário da Apple. Use o nome oficial do app no seu idioma.")
        case .weather:
            String(
                localized: "Tempo", bundle: #bundle,
                comment: "Nome do app Tempo (previsão do tempo) da Apple. Use o nome oficial do app no seu idioma.")
        case .books:
            String(localized: "Livros", bundle: #bundle, comment: "Nome do app Livros da Apple. Use o nome oficial do app no seu idioma.")
        }
    }
}

/// Um lugar de Mapas ou do Tempo, como veio no próprio link.
public struct PlaceInfo: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var name: String?
    public var address: String?

    public init(latitude: Double, longitude: Double, name: String? = nil, address: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
        self.address = address
    }

    /// Coordenadas finitas e dentro da faixa da Terra (−90…90, −180…180).
    public var hasValidCoordinates: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

/// Último estado conhecido de um evento do Calendário, guardado no cartão.
public struct EventInfo: Codable, Hashable, Sendable {
    /// Identificador do evento neste Mac (`calendarItemIdentifier`). Como o do lembrete, viaja pelo iCloud e o pacote exportado o zera.
    public var identifier: String
    /// Identificador que sobrevive entre aparelhos (`calendarItemExternalIdentifier`): sem ele, outro Mac marcaria o evento como
    /// apagado.
    public var externalIdentifier: String?
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    public var calendarTitle: String?
    /// Cor do calendário, no formato `#RRGGBB`.
    public var calendarColorHex: String?
    /// Identificador do fuso do evento (`America/Sao_Paulo`). Campo opcional do formato 18: cartões sem ele valem como antes. Só o
    /// dia inteiro o usa (o dia civil não muda de lugar); `nil` vale UTC.
    public var timeZone: String?
    /// `true` quando o evento não foi encontrado no Calendário deste Mac. Parte local de cada Mac (`SharedFieldPolicy`).
    public var isMissing: Bool

    public init(
        identifier: String,
        externalIdentifier: String? = nil,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        location: String? = nil,
        calendarTitle: String? = nil,
        calendarColorHex: String? = nil,
        timeZone: String? = nil,
        isMissing: Bool = false
    ) {
        self.identifier = identifier
        self.externalIdentifier = externalIdentifier
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.timeZone = timeZone
        self.isMissing = isMissing
    }
}

extension EventInfo {
    /// O fuso do evento: o guardado, ou UTC se faltar ou for desconhecido.
    public var eventTimeZone: TimeZone { timeZone.flatMap { TimeZone(identifier: $0) } ?? TimeZone(identifier: "UTC") ?? .gmt }

    /// O dia civil do início, `yyyy-MM-dd`, no fuso do evento.
    public var startDayKey: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = eventTimeZone
        let c = calendar.dateComponents([.year, .month, .day], from: start)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Referência do Livros (formato 19). Moldes de capa de arquivos antigos são validados na leitura e omitidos na gravação.
public struct AppLinkBook: Codable, Hashable, Sendable {
    public var author: String?
    /// Somente para leitura de cartões antigos.
    public var artworkTemplate: String?
    /// O número do livro na loja (o `id…` do fim do link), só dígitos.
    public var storeID: String?

    public init(author: String? = nil, artworkTemplate: String? = nil, storeID: String? = nil) {
        self.author = author
        self.artworkTemplate = artworkTemplate
        self.storeID = storeID
    }

    private enum CodingKeys: String, CodingKey { case author, artworkTemplate, storeID }

    private static let maxAuthorLength = 500
    private static let maxTemplateLength = 2_048
    private static let maxStoreIDLength = 20

    /// Sem nada guardado: o cartão não grava a chave `book`.
    var isEmpty: Bool { author == nil && artworkTemplate == nil && storeID == nil }

    /// Lê com os mesmos tetos do resto do cartão; autor em branco, capa fora do `mzstatic.com` e número que não é só dígitos viram `nil`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        author = (try? container.decodeIfPresent(String.self, forKey: .author)).flatMap { text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maxAuthorLength))
        }
        storeID = Self.sanitizedStoreID((try? container.decodeIfPresent(String.self, forKey: .storeID)) ?? nil)
        let template = (try? container.decodeIfPresent(String.self, forKey: .artworkTemplate)) ?? nil
        artworkTemplate = template.flatMap { Self.artworkURL(from: $0, side: 1) != nil ? $0 : nil }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(author, forKey: .author)
        try container.encodeIfPresent(storeID, forKey: .storeID)
    }

    /// O número da loja, ou `nil` se vier vazio, grande demais ou com algo que não seja dígito.
    static func sanitizedStoreID(_ text: String?) -> String? {
        guard let text, (1...maxStoreIDLength).contains(text.utf8.count), text.utf8.allSatisfy({ (0x30...0x39).contains($0) })
        else { return nil }
        return text
    }

    /// Endereço da capa no tamanho pedido, em `jpg`; `nil` sem molde válido ou se o resultado não for `https` em `mzstatic.com`.
    public func artworkURL(side: Int = 600) -> URL? {
        artworkTemplate.flatMap { Self.artworkURL(from: $0, side: side) }
    }

    private static func artworkURL(from template: String, side: Int) -> URL? {
        guard side > 0, template.count <= maxTemplateLength, template.contains("{w}") else { return nil }
        let text =
            template
            .replacingOccurrences(of: "{w}", with: String(side))
            .replacingOccurrences(of: "{h}", with: String(side))
            .replacingOccurrences(of: "{f}", with: "jpg")
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
            host == "mzstatic.com" || host.hasSuffix(".mzstatic.com")
        else { return nil }
        return url
    }
}

/// Origem e identificador oficial de um cartão de lugar do Mapas (formato 23).
/// Mantém apenas o `Place ID` oficial (isento do Anexo 6 §2.5) ou marcação de entrada fornecida pela pessoa, sem persistir
/// coordenadas, endereços ou nomes retornados pelo MapKit.
public struct AppLinkMap: Codable, Hashable, Sendable {
    public enum Origin: String, Codable, Sendable {
        case applePlaceID
        case userProvided
    }

    public var origin: Origin
    /// Identificador oficial de lugar do Apple Maps (`MKMapItem.Identifier.rawValue`), sanitizado (ASCII imprimível sem espaços, ≤ 256).
    public var placeID: String?

    private static let maxPlaceIDBytes = 256

    public init(origin: Origin, placeID: String? = nil) {
        self.origin = origin
        self.placeID = Self.sanitizedPlaceID(placeID)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        origin = try container.decode(Origin.self, forKey: .origin)
        placeID = Self.sanitizedPlaceID(try container.decodeIfPresent(String.self, forKey: .placeID))
    }

    /// Aceita apenas ASCII imprimível sem espaços (`0x21...0x7E`), entre 1 e 256 bytes.
    public static func sanitizedPlaceID(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
            (1...maxPlaceIDBytes).contains(trimmed.utf8.count),
            trimmed.utf8.allSatisfy({ (0x21...0x7E).contains($0) })
        else { return nil }
        return trimmed
    }
}

/// O cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo, Livros): o link que o app deu ao "Copiar Link" e o que já se sabe
/// dele. O que muda por app fica nos subcampos opcionais; a previsão do tempo não é guardada (é buscada ao vivo).
public struct AppLinkSnapshot: Codable, Hashable, Sendable {
    public var app: AppLinkApp
    public var url: URL
    public var title: String
    public var subtitle: String?
    /// Lugar do Tempo (e legado de Mapas anteriores ao formato 23); novos cartões `.maps` deixam `place == nil`.
    public var place: PlaceInfo?
    /// Evento do Calendário.
    public var event: EventInfo?
    /// Livro do app Livros (formato 19); só existe quando `app == .books`.
    public var book: AppLinkBook?
    /// Identidade/origem de um lugar do Mapas (formato 23); só existe quando `app == .maps`. `nil` em cartões legados.
    public var map: AppLinkMap?

    public init(
        app: AppLinkApp, url: URL, title: String, subtitle: String? = nil, place: PlaceInfo? = nil, event: EventInfo? = nil,
        book: AppLinkBook? = nil, map: AppLinkMap? = nil
    ) {
        self.app = app
        self.url = url
        self.title = title
        self.subtitle = subtitle
        self.place = place
        self.event = event
        self.book = book
        self.map = app == .maps ? map : nil
    }

    /// Tira de um cartão do Tempo o lugar que versões antigas gravaram a partir do MapKit, cujos dados não podem ir numa cópia: sobra o nome
    /// da cidade, que o app de quem recebe procura na própria lista. As cidades da lista (GeoNames) têm no máximo 4 casas decimais e não
    /// têm endereço. Sem nome de cidade, as coordenadas são do link que a pessoa colou, e ficam; com nome, não há como
    /// distinguir um link próprio do lugar antigo, e ele também vai só com o nome.
    public mutating func removeLegacyWeatherPlace() {
        guard app == .weather, let place, let name = place.name, !name.isEmpty else { return }
        let isFromList = [place.latitude, place.longitude].allSatisfy { abs($0 * 10_000 - ($0 * 10_000).rounded()) < 1e-6 }
        guard place.address != nil || !isFromList else { return }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        guard let city = name.addingPercentEncoding(withAllowedCharacters: allowed), let url = URL(string: "weather://?city=\(city)") else {
            return
        }
        self.place = nil
        subtitle = nil
        self.url = url
    }

    private enum CodingKeys: String, CodingKey {
        case app, url, title, subtitle, place, event, book, map
    }

    /// App, endereço e título são obrigatórios, e o endereço tem de ser de um link que `AppLinkClassifier` reconhece como o mesmo app
    /// (um arquivo adulterado não troca um link qualquer, como `file:`, por "Notas"): senão a leitura falha. Um lugar ou um evento
    /// ilegível ou fora da faixa vira `nil` em vez de derrubar o cartão (o link continua abrindo o app); textos grandes são cortados.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        app = try container.decode(AppLinkApp.self, forKey: .app)
        url = try container.decode(URL.self, forKey: .url)
        guard AppLinkClassifier.classify(url)?.app == app else {
            throw DecodingError.dataCorruptedError(forKey: .url, in: container, debugDescription: "Endereço incoerente com o app")
        }
        title = String(try container.decode(String.self, forKey: .title).prefix(Self.maxTitleLength))
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle).map { String($0.prefix(Self.maxSubtitleLength)) }
        var decodedPlace = (try? container.decodeIfPresent(PlaceInfo.self, forKey: .place)) ?? nil
        if decodedPlace?.hasValidCoordinates != true { decodedPlace = nil }
        if var value = decodedPlace {
            value.name = value.name.map { String($0.prefix(Self.maxTitleLength)) }
            value.address = value.address.map { String($0.prefix(Self.maxSubtitleLength)) }
            decodedPlace = value
        }
        place = decodedPlace

        var decodedEvent = (try? container.decodeIfPresent(EventInfo.self, forKey: .event)) ?? nil
        if let value = decodedEvent {
            let dates = [value.start, value.end].map(\.timeIntervalSinceReferenceDate)
            if !dates.allSatisfy(\.isFinite) || value.start > value.end { decodedEvent = nil }
        }
        if var value = decodedEvent {
            let cut = { (text: String) in String(text.prefix(Self.maxTitleLength)) }
            value.identifier = cut(value.identifier)
            value.externalIdentifier = value.externalIdentifier.map(cut)
            value.location = value.location.map(cut)
            value.calendarTitle = value.calendarTitle.map(cut)
            value.calendarColorHex = value.calendarColorHex.map(cut)
            // Fuso desconhecido vira `nil` (UTC) em vez de derrubar o evento.
            value.timeZone = value.timeZone.flatMap { TimeZone(identifier: $0) != nil ? $0 : nil }
            decodedEvent = value
        }
        event = decodedEvent

        // O livro só vale no cartão do Livros e, vazio, nem é guardado: o cartão de antes e o de agora gravam os mesmos bytes.
        let decodedBook = (try? container.decodeIfPresent(AppLinkBook.self, forKey: .book)) ?? nil
        book = app == .books ? decodedBook.flatMap { $0.isEmpty ? nil : $0 } : nil

        // Preserva `map == nil` em murais legados (2.1.5 build 30–40): nunca reclassifica legados como `.userProvided`.
        let decodedMap = (try? container.decodeIfPresent(AppLinkMap.self, forKey: .map)) ?? nil
        map = app == .maps ? decodedMap : nil
    }

    /// Tetos de texto na leitura, os mesmos que o pacote exportado confere (`BoardPortablePackage`). O de título também vale para
    /// o título que o Calendário traz de volta (`BoardModel.updateCalendarEvent`).
    static let maxTitleLength = 1_000
    private static let maxSubtitleLength = 500

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(app, forKey: .app)
        try container.encode(url, forKey: .url)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encodeIfPresent(place, forKey: .place)
        try container.encodeIfPresent(event, forKey: .event)
        try container.encodeIfPresent(book, forKey: .book)
        try container.encodeIfPresent(map, forKey: .map)
    }

    /// Extrai e sanitiza o `place-id` de uma URL do Apple Maps.
    public static func placeID(in url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        for item in items where item.name.lowercased() == "place-id" {
            if let sanitized = AppLinkMap.sanitizedPlaceID(item.value) { return sanitized }
        }
        return nil
    }

    /// Constrói a URL canônica do Apple Maps contendo apenas `place-id`.
    public static func canonicalPlaceURL(placeID: String) -> URL? {
        guard let sanitized = AppLinkMap.sanitizedPlaceID(placeID) else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/place")
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        components?.percentEncodedQueryItems = [
            URLQueryItem(name: "place-id", value: sanitized.addingPercentEncoding(withAllowedCharacters: allowed))
        ]
        return components?.url
    }

    /// Constrói uma URL do Apple Maps com o texto fornecido pela própria pessoa (`?q=`).
    public static func userSearchURL(query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        components?.percentEncodedQueryItems = [
            URLQueryItem(name: "q", value: trimmed.addingPercentEncoding(withAllowedCharacters: allowed))
        ]
        return components?.url
    }

    /// Se o título de um cartão `.maps` foi escrito pela pessoa. Só assim ele pode aparecer sem o mapa Apple visível: o que não tem
    /// autoria pode ter vindo do MapKit (Anexo 6 §2.4). Um link colado sem nome guarda só o nome do app, que não é autoria.
    public func hasAuthoredMapTitle(_ title: String, titleSetByUser: Bool) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return titleSetByUser || (map?.origin == .userProvided && !Self.defaultMapTitles.contains(trimmed))
    }

    /// O nome do app Mapas nos idiomas do Buvard: um link colado num idioma e aberto em outro continua sem título próprio.
    private static let defaultMapTitles: Set<String> = ["Mapas", "Maps", "Karten", "Plans"]

    /// Indica se o cartão do Mapas aponta para um lugar concreto (Place ID, link curto, consulta ou legado com coordenadas),
    /// mantendo a geometria estável (`240 × 240`) online e offline.
    public var hasMapLocationReference: Bool {
        guard app == .maps else { return false }
        if map?.placeID != nil || place != nil { return true }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        if components.host?.lowercased() == "maps.apple", components.path.hasPrefix("/p/") { return true }
        let keys = Set(
            (components.queryItems ?? []).compactMap { item -> String? in
                guard let value = item.value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return item.name.lowercased()
            })
        return !keys.isDisjoint(with: ["place-id", "coordinate", "ll", "q", "address"])
    }

    /// URL segura para compartilhamento ou área de transferência de um cartão `.maps`. O link que a pessoa colou continua apontando
    /// para o mesmo ponto, sem o nome e o endereço que o Mapas pôs ao lado dele; um cartão antigo, de origem desconhecida, nunca
    /// leva `coordinate`/`ll`/`address`/`name`.
    public func sanitizedMapsExportURL(cardTitle: String, titleSetByUser: Bool) -> URL {
        if let placeID = map?.placeID ?? Self.placeID(in: url), let canonical = Self.canonicalPlaceURL(placeID: placeID) {
            return canonical
        }
        if map?.origin == .userProvided,
            let cleaned = WebLink.removingCredentials(from: url),
            var components = URLComponents(url: cleaned, resolvingAgainstBaseURL: false)
        {
            // Sem ponto no link, o endereço é a única localização: fica.
            guard let items = components.percentEncodedQueryItems,
                items.contains(where: { ["coordinate", "ll"].contains($0.name.lowercased()) && $0.value?.isEmpty == false })
            else { return cleaned }
            components.percentEncodedQueryItems = items.filter { !["name", "address"].contains($0.name.lowercased()) }
            return components.url ?? cleaned
        }
        // Legado (map == nil) ou URL sem place-id com parâmetros de lugar: nunca redistribui coordenadas/endereços.
        if titleSetByUser, let queryURL = Self.userSearchURL(query: cardTitle) {
            return queryURL
        }
        return URL(string: "https://maps.apple.com/")!
    }

    /// Chave para reconhecer o mesmo item copiado duas vezes: no Calendário, o evento (o id entre aparelhos, senão o deste Mac) mais o
    /// dia do início, porque um evento repetido tem o mesmo id em todas as ocorrências; nos outros, o endereço (`WebLink.dedupeKey`, que devolve o próprio texto para esquemas que não são da web).
    public var dedupeKey: String {
        // Um evento desligado (pacote de fora: id vazio) não tem identidade própria e cai no endereço, como os outros.
        if app == .calendar, let event, let id = event.externalIdentifier ?? (event.identifier.isEmpty ? nil : event.identifier) {
            return "\(id)|\(event.startDayKey)"
        }
        // O mesmo livro tem o mesmo número em qualquer loja (`/br/book/…` e `/us/book/…`).
        if app == .books, let id = book?.storeID { return "books|\(id)" }
        // O mesmo lugar identificado por Place ID tem identidade única independentemente de parâmetros extras na URL.
        if app == .maps, let id = map?.placeID ?? Self.placeID(in: url) { return "maps|\(id)" }
        return WebLink.dedupeKey(for: url)
    }

    /// O título, ou o nome do app quando ele está em branco.
    public var displayName: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? app.displayName : trimmed
    }

    /// O app, o subtítulo e o aviso de não encontrado, na ordem em que a voz os lê; o título fica por conta do rótulo do cartão.
    /// Em Mapas, nunca lê `subtitle` nem endereço persistido sem mapa visível (Anexo 6 §2.4).
    public var spokenDetails: [String] {
        var parts = [app.displayName]
        if app != .maps, let subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if event?.isMissing == true {
            parts.append(
                String(
                    localized: "não encontrado", bundle: #bundle,
                    comment: "Lido em voz alta (VoiceOver) quando o evento do Calendário de um cartão não existe mais."))
        }
        return parts
    }
}
