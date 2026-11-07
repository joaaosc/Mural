import Foundation

/// O app da Apple que um cartão de app abre. O `rawValue` é contrato (está nos murais e no iCloud): nunca renomear. Um caso novo
/// exige subir o formato (`Board.currentFormatVersion`): uma build anterior não lê o cartão com um app que não conhece.
public enum AppLinkApp: String, Codable, Sendable, CaseIterable, Identifiable {
    case notes, shortcuts, maps, calendar, weather

    public var id: String { rawValue }

    /// Nome em português, reserva para a busca e para quando não há o nome localizado do sistema.
    public var displayName: String {
        switch self {
        case .notes: "Notas"
        case .shortcuts: "Atalhos"
        case .maps: "Mapas"
        case .calendar: "Calendário"
        case .weather: "Tempo"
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

/// O cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo): o link que o app deu ao "Copiar Link" e o que já se sabe
/// dele. O que muda por app fica nos subcampos opcionais; a previsão do tempo não é guardada (é buscada ao vivo).
public struct AppLinkSnapshot: Codable, Hashable, Sendable {
    public var app: AppLinkApp
    public var url: URL
    public var title: String
    public var subtitle: String?
    /// Lugar de Mapas e do Tempo, quando o link traz coordenadas.
    public var place: PlaceInfo?
    /// Evento do Calendário.
    public var event: EventInfo?

    public init(
        app: AppLinkApp, url: URL, title: String, subtitle: String? = nil, place: PlaceInfo? = nil, event: EventInfo? = nil
    ) {
        self.app = app
        self.url = url
        self.title = title
        self.subtitle = subtitle
        self.place = place
        self.event = event
    }

    private enum CodingKeys: String, CodingKey {
        case app, url, title, subtitle, place, event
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
    }

    /// Chave para reconhecer o mesmo item copiado duas vezes: no Calendário, o evento (o id entre aparelhos, senão o deste Mac) mais o
    /// dia do início, porque um evento repetido tem o mesmo id em todas as ocorrências; nos outros, o endereço (`WebLink.dedupeKey`, que devolve o próprio texto para esquemas que não são da web).
    public var dedupeKey: String {
        // Um evento desligado (pacote de fora: id vazio) não tem identidade própria e cai no endereço, como os outros.
        if app == .calendar, let event, let id = event.externalIdentifier ?? (event.identifier.isEmpty ? nil : event.identifier) {
            return "\(id)|\(event.startDayKey)"
        }
        return WebLink.dedupeKey(for: url)
    }

    /// O título, ou o nome do app quando ele está em branco.
    public var displayName: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? app.displayName : trimmed
    }

    /// O app, o subtítulo e o aviso de não encontrado, na ordem em que a voz os lê; o título fica por conta do rótulo do cartão.
    public var spokenDetails: [String] {
        var parts = [app.displayName]
        if let subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if event?.isMissing == true { parts.append("não encontrado") }
        return parts
    }
}
