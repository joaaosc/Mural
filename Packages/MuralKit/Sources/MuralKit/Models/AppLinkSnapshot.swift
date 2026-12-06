import Foundation

/// O app da Apple que um cartão de app abre. O `rawValue` é contrato (está nos murais e no iCloud): nunca renomear. Um caso novo
/// exige subir o formato (`Board.currentFormatVersion`): uma build anterior não lê o cartão com um app que não conhece.
public enum AppLinkApp: String, Codable, Sendable, CaseIterable, Identifiable {
    case notes, shortcuts, maps, calendar, weather, books

    public var id: String { rawValue }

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

/// O que se sabe de um livro do app Livros além do endereço (cartão `AppLinkApp.books`, formato 19). Tudo é opcional: o link sozinho
/// só dá o `storeID`; autor e capa chegam quando alguém os busca. O que vem de fora é validado na leitura (um valor inválido vira
/// `nil`, sem derrubar o cartão), porque o molde da capa viaja num mural que pode ser de outra pessoa.
public struct AppLinkBook: Codable, Hashable, Sendable {
    public var author: String?
    /// Molde do endereço da capa, com `{w}`, `{h}` e `{f}`, como o da música. Só vale se resolver para `https` em `mzstatic.com`.
    public var artworkTemplate: String?
    /// O número do livro na loja (o `id…` do fim do link), só dígitos.
    public var storeID: String?

    public init(author: String? = nil, artworkTemplate: String? = nil, storeID: String? = nil) {
        self.author = author
        self.artworkTemplate = artworkTemplate
        self.storeID = storeID
    }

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

/// O cartão de um app da Apple (Notas, Atalhos, Mapas, Calendário, Tempo, Livros): o link que o app deu ao "Copiar Link" e o que já se sabe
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
    /// Livro do app Livros (formato 19); só existe quando `app == .books`.
    public var book: AppLinkBook?

    public init(
        app: AppLinkApp, url: URL, title: String, subtitle: String? = nil, place: PlaceInfo? = nil, event: EventInfo? = nil,
        book: AppLinkBook? = nil
    ) {
        self.app = app
        self.url = url
        self.title = title
        self.subtitle = subtitle
        self.place = place
        self.event = event
        self.book = book
    }

    private enum CodingKeys: String, CodingKey {
        case app, url, title, subtitle, place, event, book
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
        if event?.isMissing == true {
            parts.append(
                String(
                    localized: "não encontrado", bundle: #bundle,
                    comment: "Lido em voz alta (VoiceOver) quando o evento do Calendário de um cartão não existe mais."))
        }
        return parts
    }
}
