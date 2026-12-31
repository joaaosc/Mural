import Foundation
import Testing

@testable import MuralKit

@Suite("Cartão de app no formato 18")
struct AppLinkSnapshotTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000.25)
    private static let mapsURL = URL(string: "https://maps.apple.com/place?coordinate=1,2&name=Lugar")!

    private static func event(isMissing: Bool = false) -> EventInfo {
        EventInfo(
            identifier: "EV-LOCAL", externalIdentifier: "EV-EXT", start: date, end: date.addingTimeInterval(3_600), isAllDay: false,
            location: "Sala 2", calendarTitle: "Trabalho", calendarColorHex: "#336699", isMissing: isMissing)
    }

    private static func calendarItem(isMissing: Bool = true) -> BoardItem {
        BoardItem(
            kind: .appLink, title: "Reunião", createdAt: date,
            appLink: AppLinkSnapshot(
                app: .calendar, url: URL(string: "ical://ekevent/EV-LOCAL")!, title: "Reunião", event: event(isMissing: isMissing)))
    }

    private static func mapsItem() -> BoardItem {
        BoardItem(
            kind: .appLink, title: "Lugar", createdAt: date,
            appLink: AppLinkSnapshot(
                app: .maps, url: mapsURL, title: "Lugar", subtitle: "Rua A",
                place: PlaceInfo(latitude: 1, longitude: 2, name: "Lugar", address: "Rua A")))
    }

    // MARK: Codificação

    @Test("Ida e volta pelo JSON; o app é gravado pelo nome, que é contrato")
    func codingRoundTrip() throws {
        for item in [Self.calendarItem(), Self.mapsItem()] {
            #expect(try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(item)) == item)
        }
        #expect(AppLinkApp.allCases.map(\.rawValue) == ["notes", "shortcuts", "maps", "calendar", "weather", "books"])
        #expect(AppLinkApp.allCases.map(\.displayName) == ["Notas", "Atalhos", "Mapas", "Calendário", "Tempo", "Livros"])
    }

    @Test("Lugar ou evento ilegível vira nil sem derrubar o cartão; app desconhecido não é lido")
    func tolerantDecoding() throws {
        let json = #"{"app":"maps","url":"https://maps.apple.com/?q=x","title":"x","place":{"latitude":"norte"},"event":7}"#
        let snapshot = try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.app == .maps && snapshot.place == nil && snapshot.event == nil)

        let unknown = #"{"app":"music","url":"https://example.com","title":"x"}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(unknown.utf8)) }
    }

    @Test("A identidade do evento é o id entre aparelhos mais o dia; a dos outros, o endereço")
    func dedupeKey() throws {
        #expect(try #require(Self.calendarItem().appLink).dedupeKey == "EV-EXT|2026-05-09")
        let maps = try #require(Self.mapsItem().appLink)
        #expect(maps.dedupeKey == WebLink.dedupeKey(for: Self.mapsURL))
        let notes = AppLinkSnapshot(app: .notes, url: URL(string: "applenotes:note/1")!, title: " ")
        #expect(notes.dedupeKey == "applenotes:note/1")
        #expect(notes.displayName == "Notas", "título em branco usa o nome do app")
    }

    // MARK: Livros

    private static let booksURL = URL(string: "https://books.apple.com/br/book/dom-casmurro/id1234567890")!
    private static let artwork = "https://is1-ssl.mzstatic.com/image/thumb/Publication/abc/{w}x{h}bb.{f}"

    private static func booksSnapshot(book: AppLinkBook?) -> AppLinkSnapshot {
        AppLinkSnapshot(app: .books, url: booksURL, title: "Dom Casmurro", book: book)
    }

    /// O JSON do cartão do Livros com o trecho de `book` dado, para provar a leitura de arquivos de fora.
    private static func decodeBooks(book: String, app: String = "books") throws -> AppLinkSnapshot {
        let json = #"{"app":"\#(app)","url":"\#(booksURL.absoluteString)","title":"x","book":\#(book)}"#
        return try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8))
    }

    @Test("A capa legada é lida, mas não volta a ser gravada; autor, loja e título são preservados")
    func bookRoundTripAndOmission() throws {
        let book = AppLinkBook(author: "Machado de Assis", artworkTemplate: Self.artwork, storeID: "1234567890")
        let snapshot = Self.booksSnapshot(book: book)
        let encoded = try JSONEncoder().encode(snapshot)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let encodedBook = try #require(object["book"] as? [String: Any])
        #expect(encodedBook["artworkTemplate"] == nil)
        #expect(encodedBook["author"] as? String == "Machado de Assis")
        #expect(encodedBook["storeID"] as? String == "1234567890")
        let decoded = try JSONDecoder().decode(AppLinkSnapshot.self, from: encoded)
        #expect(decoded.title == snapshot.title)
        #expect(decoded.book == AppLinkBook(author: book.author, storeID: book.storeID))
        #expect(book.artworkURL(side: 300)?.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/Publication/abc/300x300bb.jpg")

        let legacy = try Self.decodeBooks(book: #"{"author":"Ana","artworkTemplate":"\#(Self.artwork)","storeID":"1234567890"}"#)
        #expect(legacy.book?.artworkTemplate == Self.artwork, "a leitura legada ainda aceita a capa")
        let rewritten = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any]
        let rewrittenBook = try #require(rewritten?["book"] as? [String: Any])
        #expect(rewrittenBook["artworkTemplate"] == nil)
        #expect(rewrittenBook["author"] as? String == "Ana" && rewrittenBook["storeID"] as? String == "1234567890")

        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.booksSnapshot(book: nil))) as? [String: Any]
        #expect(try #require(plain)["book"] == nil)
        let maps = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try #require(Self.mapsItem().appLink))) as? [String: Any]
        #expect(try #require(maps)["book"] == nil)
    }

    @Test("Capa fora de https em mzstatic.com, número que não é só dígitos e tipos errados viram nil, sem derrubar o cartão")
    func bookIsValidatedOnRead() throws {
        for template in [
            "http://is1-ssl.mzstatic.com/{w}x{h}.{f}", "https://evil.com/{w}x{h}.{f}", "https://mzstatic.com.evil.com/{w}.{f}",
            "https://music.apple.com/{w}.{f}", "https://is1-ssl.mzstatic.com/sem-largura.jpg", "file:///{w}",
        ] {
            let snapshot = try Self.decodeBooks(book: #"{"author":"Ana","artworkTemplate":"\#(template)"}"#)
            #expect(snapshot.book == AppLinkBook(author: "Ana"), "\(template)")
        }
        #expect(try Self.decodeBooks(book: #"{"storeID":"12ab"}"#).book == nil)
        #expect(try Self.decodeBooks(book: #"{"storeID":"123456789012345678901"}"#).book == nil, "mais de 20 dígitos")
        #expect(try Self.decodeBooks(book: #"{"author":42,"storeID":7}"#).book == nil, "tipo errado")
        #expect(try Self.decodeBooks(book: #""solto""#).book == nil, "livro que nem é objeto")
        let long = String(repeating: "a", count: 800)
        #expect(try Self.decodeBooks(book: #"{"author":"\#(long)"}"#).book?.author?.count == 500)
        #expect(try Self.decodeBooks(book: #"{"author":"   "}"#).book == nil, "autor em branco")
    }

    @Test("O livro só existe no cartão do Livros: em outro app o campo é descartado")
    func bookIsDroppedForOtherApps() throws {
        let json = #"{"app":"maps","url":"https://maps.apple.com/?q=x","title":"x","book":{"storeID":"1"}}"#
        #expect(try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8)).book == nil)
    }

    @Test("Um endereço que não é do Livros não vira cartão do Livros")
    func booksRequiresABooksURL() {
        let json = #"{"app":"books","url":"https://example.com/book/id1","title":"x"}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8)) }
    }

    @Test("O mesmo livro em outra loja tem a mesma identidade; sem número, vale o endereço")
    func booksDedupeKey() throws {
        let br = Self.booksSnapshot(book: AppLinkBook(storeID: "1234567890"))
        let us = AppLinkSnapshot(
            app: .books, url: URL(string: "https://books.apple.com/us/book/casmurro/id1234567890")!, title: "Casmurro",
            book: AppLinkBook(storeID: "1234567890"))
        #expect(br.dedupeKey == us.dedupeKey && br.dedupeKey == "books|1234567890")
        #expect(Self.booksSnapshot(book: nil).dedupeKey == WebLink.dedupeKey(for: Self.booksURL))
    }

    // MARK: Partes locais

    @Test("Só o não encontrado do evento é local; o id do evento viaja pelo iCloud, como o do lembrete")
    func sharedDropsOnlyIsMissing() throws {
        let shared = try #require(SharedFieldPolicy.shared(Self.calendarItem()).appLink?.event)
        #expect(!shared.isMissing)
        #expect(shared.identifier == "EV-LOCAL" && shared.externalIdentifier == "EV-EXT")
        #expect(SharedFieldPolicy.scope(of: .appLink) == .shared)
        #expect(SharedFieldPolicy.localAppLinkKeys == ["isMissing"])
    }

    @Test("O cartão que chega mantém o não encontrado deste Mac só quando é o mesmo evento")
    func preservingLocalFieldsNeedsTheSameEvent() throws {
        let local = Self.calendarItem(isMissing: true)
        let incoming = SharedFieldPolicy.shared(local)
        #expect(SharedFieldPolicy.preservingLocalFields(of: local, in: incoming).appLink?.event?.isMissing == true)

        var other = incoming
        other.appLink?.event?.externalIdentifier = "OUTRO"
        #expect(SharedFieldPolicy.preservingLocalFields(of: local, in: other).appLink?.event?.isMissing == false)
    }

    @Test("A importação de um pacote e a cópia para outras pessoas desligam o evento do Calendário")
    func importAndShareExportDetachTheEvent() throws {
        let board = Board(items: [Self.calendarItem()])
        let imported = try BoardImportNormalizer.normalize(board, itemsURL: FileManager.default.temporaryDirectory)
        let normalized = try #require(imported.items.first?.appLink?.event)
        #expect(normalized.identifier.isEmpty && normalized.externalIdentifier == nil && !normalized.isMissing)

        let exported = try #require(
            try BoardShareExporter.sharedItem(board.items[0], sizes: [:]).appLink?.event)
        #expect(exported.identifier.isEmpty && exported.externalIdentifier == nil && !exported.isMissing)
    }

    @Test("Mapas: legado sem map não é reclassificado e compartilhamento é fail-closed sem coordenadas ou endereço")
    func mapsLegacyPreservedAndShareFailClosed() throws {
        let legacyJSON =
            #"{"app":"maps","url":"https://maps.apple.com/place?coordinate=-23.55,-46.63&name=Cafe&address=Rua%20A","#
            + #""title":"Cafe","subtitle":"Rua A","#
            + #""place":{"latitude":-23.55,"longitude":-46.63,"name":"Cafe","address":"Rua A"}}"#
        let decoded = try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(decoded.map == nil, "legado nunca é reclassificado como .userProvided")
        #expect(decoded.spokenDetails == [AppLinkApp.maps.displayName])

        let legacyItem = BoardItem(kind: .appLink, title: "Cafe", appLink: decoded, titleSetByUser: false)
        let exportedNoTitle = try BoardShareExporter.sharedItem(legacyItem, sizes: [:])
        #expect(exportedNoTitle.appLink?.place == nil && exportedNoTitle.appLink?.subtitle == nil)
        #expect(exportedNoTitle.appLink?.url.absoluteString == "https://maps.apple.com/")
        #expect(exportedNoTitle.title == AppLinkApp.maps.displayName)

        let authoredLegacy = BoardItem(kind: .appLink, title: "Meu Café", appLink: decoded, titleSetByUser: true)
        let exportedAuthored = try BoardShareExporter.sharedItem(authoredLegacy, sizes: [:])
        #expect(exportedAuthored.appLink?.place == nil && exportedAuthored.appLink?.subtitle == nil)
        #expect(exportedAuthored.appLink?.url.absoluteString == "https://maps.apple.com/?q=Meu%20Caf%C3%A9")
        #expect(exportedAuthored.title == "Meu Café")

        let placeIDItem = BoardItem(
            kind: .appLink, title: "Restaurante",
            appLink: AppLinkSnapshot(
                app: .maps, url: try #require(URL(string: "https://maps.apple.com/place?place-id=I999&coordinate=1,2")),
                title: "Restaurante", subtitle: "Rua X", place: PlaceInfo(latitude: 1, longitude: 2, name: "R", address: "Rua X")),
            titleSetByUser: false)
        let exportedPlaceID = try BoardShareExporter.sharedItem(placeIDItem, sizes: [:])
        #expect(exportedPlaceID.appLink?.url.absoluteString == "https://maps.apple.com/place?place-id=I999")
        #expect(exportedPlaceID.appLink?.map == AppLinkMap(origin: .applePlaceID, placeID: "I999"))
        #expect(exportedPlaceID.appLink?.place == nil && exportedPlaceID.appLink?.subtitle == nil)
        #expect(exportedPlaceID.title == AppLinkApp.maps.displayName)

        // Cartão renomeado: o nome que veio do MapKit também sai do título guardado no link.
        var renamed = placeIDItem
        renamed.title = "Jantar"
        renamed.titleSetByUser = true
        let exportedRenamed = try BoardShareExporter.sharedItem(renamed, sizes: [:])
        #expect(exportedRenamed.title == "Jantar" && exportedRenamed.appLink?.title == "Jantar")
    }

    @Test(
        "Mapas: o link que a pessoa colou continua apontando para o lugar na cópia; nome e endereço só ficam se não houver ponto",
        arguments: [
            ("https://maps.apple.com/?ll=-23.55,-46.63", "https://maps.apple.com/?ll=-23.55,-46.63"),
            (
                "https://maps.apple.com/place?coordinate=-23.55,-46.63&name=Cafe&address=Rua%20A",
                "https://maps.apple.com/place?coordinate=-23.55,-46.63"
            ),
            ("https://maps.apple.com/?ll=1,2&q=Padaria%2BCaf%C3%A9", "https://maps.apple.com/?ll=1,2&q=Padaria%2BCaf%C3%A9"),
            ("https://maps.apple.com/?address=Rua%20A,%2010", "https://maps.apple.com/?address=Rua%20A,%2010"),
            ("https://ana:segredo@maps.apple.com/?ll=1,2", "https://maps.apple.com/?ll=1,2"),
        ])
    func pastedMapLinkKeepsItsLocation(pasted: String, expected: String) throws {
        let url = try #require(URL(string: pasted))
        let snapshot = AppLinkSnapshot(app: .maps, url: url, title: "Mapas", map: AppLinkMap(origin: .userProvided))
        #expect(snapshot.sanitizedMapsExportURL(cardTitle: "Mapas", titleSetByUser: false).absoluteString == expected)
        let shared = try BoardShareExporter.sharedItem(BoardItem(kind: .appLink, title: "Mapas", appLink: snapshot), sizes: [:])
        #expect(shared.appLink?.url.absoluteString == expected)
    }

    @Test("Título de lugar do Mapas só conta como da pessoa quando ela o escreveu; o nome do app não é título")
    func mapTitleAuthorship() throws {
        func item(_ title: String, map: AppLinkMap?, byUser: Bool = false) throws -> BoardItem {
            let url = try #require(URL(string: "https://maps.apple/p/abc"))
            return BoardItem(
                kind: .appLink, title: title, appLink: AppLinkSnapshot(app: .maps, url: url, title: title, map: map),
                titleSetByUser: byUser)
        }
        #expect(try item("Mapas", map: AppLinkMap(origin: .userProvided)).hasUnauthoredMapTitle)
        #expect(try item("Maps", map: AppLinkMap(origin: .userProvided)).hasUnauthoredMapTitle)
        #expect(try item("Café", map: nil).hasUnauthoredMapTitle)
        #expect(try item("Café", map: AppLinkMap(origin: .applePlaceID, placeID: "I1")).hasUnauthoredMapTitle)
        #expect(try !item("Casa da vó", map: AppLinkMap(origin: .userProvided)).hasUnauthoredMapTitle)
        #expect(try !item("Mapas", map: nil, byUser: true).hasUnauthoredMapTitle)
        #expect(!BoardItem(kind: .sticky, title: "Mapas").hasUnauthoredMapTitle)
    }

    @Test("Renomear um lugar do Mapas marca o título como da pessoa")
    @MainActor
    func renamingMapPlace() throws {
        let url = try #require(AppLinkSnapshot.canonicalPlaceURL(placeID: "I1"))
        let snapshot = AppLinkSnapshot(
            app: .maps, url: url, title: "Mapas", map: AppLinkMap(origin: .applePlaceID, placeID: "I1"))
        let item = BoardItem(kind: .appLink, title: "Mapas", appLink: snapshot)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralMaps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(items: [item]), store: BoardStore(directory: directory))
        #expect(model.renameItem(item.id, to: "Hotel"))
        let renamed = try #require(model.item(id: item.id))
        #expect(renamed.title == "Hotel" && renamed.titleSetByUser && !renamed.hasUnauthoredMapTitle)
    }

    // MARK: Versão e pacote

    @Test("Cartão de app exige a versão 18, também no iCloud; sem ele, o mural volta à versão de antes")
    func requiresIntegrationsVersion() {
        var board = Board(items: [BoardItem(kind: .sticky, title: "p", createdAt: Self.date)])
        #expect(board.formatVersion == 1)
        board.items.append(Self.mapsItem())
        #expect(board.requiredFormatVersion == Board.integrationsFormatVersion)
        #expect(board.syncFormatVersion == Board.integrationsFormatVersion)
        board.items.removeLast()
        #expect(board.requiredFormatVersion == 1)
        #expect(!ItemKind.appLink.storesFile)
    }

    @Test("Leitura recusa URL incoerente com o app e esquema fora da lista, em qualquer origem")
    func decodingRejectsIncoherentURL() {
        for url in ["file:///etc/passwd", "https://example.com", "applenotes:note/1"] {
            let json = #"{"app":"maps","url":"\#(url)","title":"x"}"#
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8)) }
        }
    }

    @Test("Cartão de Notas já gravado continua decodificando")
    func decodingKeepsSavedNotes() throws {
        let json = #"{"app":"notes","url":"applenotes:note/1","title":"Compras"}"#
        let snapshot = try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.app == .notes)
    }

    @Test("Leitura descarta coordenada fora da faixa e evento invertido, e corta texto acima do teto")
    func decodingSanitizesDetails() throws {
        func decode(_ json: String) throws -> AppLinkSnapshot {
            try JSONDecoder().decode(AppLinkSnapshot.self, from: Data(json.utf8))
        }
        let place = #"{"latitude":91,"longitude":0}"#
        #expect(try decode(#"{"app":"maps","url":"https://maps.apple.com/?q=x","title":"x","place":\#(place)}"#).place == nil)
        let nan = #"{"app":"maps","url":"https://maps.apple.com/?q=x","title":"x","place":{"latitude":1,"longitude":181}}"#
        #expect(try decode(nan).place == nil)

        let event = #"{"identifier":"E","start":10,"end":5,"isAllDay":false,"isMissing":false}"#
        let calendar = try decode(#"{"app":"calendar","url":"ical://ekevent/E","title":"x","event":\#(event)}"#)
        #expect(calendar.event == nil)

        let long = String(repeating: "a", count: 2_000)
        let snapshot = try decode(
            #"{"app":"maps","url":"https://maps.apple.com/?q=x","title":"\#(long)","subtitle":"\#(long)","place":{"latitude":1,"longitude":2,"name":"\#(long)","address":"\#(long)"}}"#
        )
        #expect(snapshot.title.count == 1_000 && snapshot.subtitle?.count == 500)
        #expect(snapshot.place?.name?.count == 1_000 && snapshot.place?.address?.count == 500)
    }

    @Test("Pacote recusa link que não é de app, app trocado, texto longo e coordenada fora da faixa")
    func packageValidation() async throws {
        let items = FileManager.default.temporaryDirectory.appendingPathComponent("MuralAppLink-\(UUID().uuidString)/Items")
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: items.deletingLastPathComponent()) }
        let service = BoardPortablePackageService()
        try await service.validateBoard(Board(items: [Self.mapsItem(), Self.calendarItem()]), itemsURL: items)

        var web = Self.mapsItem()
        web.appLink?.url = URL(string: "https://example.com")!
        var swapped = Self.mapsItem()
        swapped.appLink?.app = .notes
        var long = Self.mapsItem()
        long.appLink?.subtitle = String(repeating: "a", count: 501)
        var farAway = Self.mapsItem()
        farAway.appLink?.place?.latitude = 95
        let stray = BoardItem(kind: .sticky, title: "p", appLink: Self.mapsItem().appLink)
        for item in [web, swapped, long, farAway, stray] {
            await #expect(throws: BoardPortablePackageError.invalidAppLink(item.id)) {
                try await service.validateBoard(Board(items: [item]), itemsURL: items)
            }
        }
    }

    // MARK: Modelo

    @Test("Importar links de app pula os repetidos do lote e os que já estão na mesma pasta")
    @MainActor
    func importSkipsDuplicates() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralAppLinkModel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(items: [Self.mapsItem()]), store: BoardStore(directory: directory), persistence: .deferred)
        let notes = AppLinkDraft(app: .notes, url: URL(string: "applenotes:note/1")!, title: "Compras")
        let maps = try #require(AppLinkClassifier.classify(Self.mapsURL))

        let created = model.importAppLinks([notes, notes, maps])
        #expect(created.count == 1, "a nota repetida e o lugar que já estava no mural ficam de fora")
        let item = try #require(model.item(id: created[0]))
        #expect(item.kind == .appLink && item.title == "Compras" && item.appLink?.app == .notes)
        #expect(model.board.formatVersion == Board.integrationsFormatVersion)

        let place = PlaceInfo(latitude: 3, longitude: 4, name: "Novo")
        #expect(model.updateAppLinkPlace(itemID: created[0], place: place, subtitle: "Rua B"))
        #expect(model.item(id: created[0])?.appLink?.place == place)
        #expect(!model.updateAppLinkPlace(itemID: created[0], place: place, subtitle: "Rua B"), "nada mudou")

        // Cartões do Mapas nunca aceitam gravação de `place`/`subtitle` vindos do MapKit (Anexo 6 §2.5).
        let mapsID = try #require(model.board.items.first { $0.appLink?.app == .maps }?.id)
        #expect(!model.updateAppLinkPlace(itemID: mapsID, place: place, subtitle: "Rua Nova"))
    }

    @Test("Evento repetido: cada ocorrência (dia civil no fuso do evento) tem a sua chave")
    func recurringDedupeKey() throws {
        let first = Self.date
        func snapshot(_ start: Date, zone: String? = nil) -> AppLinkSnapshot {
            let info = EventInfo(identifier: "A", externalIdentifier: "EXT", start: start, end: start, timeZone: zone)
            return AppLinkSnapshot(app: .calendar, url: URL(string: "ical://ekevent/1/A")!, title: "R", event: info)
        }
        #expect(snapshot(first).dedupeKey != snapshot(first.addingTimeInterval(7 * 86_400)).dedupeKey)
        #expect(snapshot(first).dedupeKey == snapshot(first.addingTimeInterval(3_600)).dedupeKey, "mesmo dia, mesma chave")
        // 06:13 UTC é 18:13 do dia anterior em Honolulu (UTC−10).
        #expect(snapshot(first, zone: "Pacific/Honolulu").dedupeKey == "EXT|2026-05-08")
    }

    @Test("Fuso do evento: ida e volta, e fuso desconhecido vira nil sem derrubar o evento")
    func eventTimeZone() throws {
        var info = Self.event()
        info.timeZone = "America/Sao_Paulo"
        let snapshot = AppLinkSnapshot(app: .calendar, url: URL(string: "ical://ekevent/1/A")!, title: "R", event: info)
        #expect(try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(snapshot)).event?.timeZone == "America/Sao_Paulo")
        info.timeZone = "Nao/Existe"
        let bad = AppLinkSnapshot(app: .calendar, url: URL(string: "ical://ekevent/1/A")!, title: "R", event: info)
        let decoded = try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(bad))
        #expect(decoded.event != nil && decoded.event?.timeZone == nil)
        #expect(decoded.event?.eventTimeZone.identifier == "GMT" || decoded.event?.eventTimeZone.identifier == "UTC")
    }

    @Test("Conferir o evento mantém o identificador local guardado quando o externo é o mesmo")
    @MainActor
    func updateKeepsIdentifier() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralAppLinkEvent-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = Self.calendarItem(isMissing: false)
        let model = BoardModel(board: Board(items: [item]), store: BoardStore(directory: directory), persistence: .deferred)
        var seen = Self.event()
        seen.identifier = "EV-OUTRO-MAC"
        #expect(!model.updateCalendarEvent(itemID: item.id, event: seen), "só o identificador mudou: nada a gravar")
        #expect(model.item(id: item.id)?.appLink?.event?.identifier == "EV-LOCAL")
        seen.location = "Sala 9"
        #expect(model.updateCalendarEvent(itemID: item.id, event: seen))
        #expect(model.item(id: item.id)?.appLink?.event?.identifier == "EV-LOCAL")
        #expect(model.item(id: item.id)?.appLink?.event?.location == "Sala 9")
    }

    // MARK: Título do evento

    /// Um mural com um cartão de evento. `storedTitle` é o título guardado no snapshot; `cardTitle`, o nome que o cartão mostra (por
    /// padrão o `displayName`, como na criação). Quem chama apaga `directory`.
    @MainActor
    private static func titledModel(
        storedTitle: String = "Reunião", cardTitle: String? = nil
    ) -> (model: BoardModel, id: UUID, directory: URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralAppLinkTitle-\(UUID().uuidString)")
        var item = calendarItem(isMissing: false)
        item.appLink?.title = storedTitle
        item.title = cardTitle ?? item.appLink?.displayName ?? storedTitle
        let model = BoardModel(board: Board(items: [item]), store: BoardStore(directory: directory), persistence: .deferred)
        return (model, item.id, directory)
    }

    @Test("Título novo no Calendário: o cartão que ninguém renomeou acompanha, vez após vez")
    @MainActor
    func calendarTitleFollowsUnrenamedCard() {
        let (model, id, directory) = Self.titledModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "  Reunião de planejamento \n") == true)
        #expect(model.item(id: id)?.title == "Reunião de planejamento")
        #expect(model.item(id: id)?.appLink?.title == "Reunião de planejamento")
        #expect(model.item(id: id)?.appLink?.event == Self.event(), "só o título mudou")
        // O nome do cartão segue igual ao do snapshot, então o título seguinte também é acompanhado.
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Planejamento") == true)
        #expect(model.item(id: id)?.title == "Planejamento")
        #expect(model.item(id: id)?.appLink?.title == "Planejamento")
    }

    @Test("Título guardado em branco: o cartão mostra o nome do app e passa a mostrar o do Calendário")
    @MainActor
    func calendarTitleFillsBlankStoredTitle() {
        let (model, id, directory) = Self.titledModel(storedTitle: "")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.item(id: id)?.title == "Calendário")
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Reunião") == true)
        #expect(model.item(id: id)?.title == "Reunião")
        #expect(model.item(id: id)?.appLink?.title == "Reunião")
    }

    @Test("Evento sem título criado em outro idioma continua acompanhando o Calendário sem sobrescrever nome dado pela pessoa")
    @MainActor
    func calendarTitleFillsBlankStoredTitleAcrossLanguages() {
        let (model, id, directory) = Self.titledModel(storedTitle: "", cardTitle: "Calendar")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Reunião") == true)
        #expect(model.item(id: id)?.title == "Reunião")
        #expect(model.item(id: id)?.appLink?.title == "Reunião")

        let (renamed, renamedID, renamedDir) = Self.titledModel(storedTitle: "", cardTitle: "Meu encontro")
        defer { try? FileManager.default.removeItem(at: renamedDir) }
        #expect(renamed.updateCalendarEvent(itemID: renamedID, event: Self.event(), title: "Reunião") == true)
        #expect(renamed.item(id: renamedID)?.title == "Meu encontro")
        #expect(renamed.item(id: renamedID)?.appLink?.title == "Reunião")

        // Cartão sem título explicitamente renomeado pela pessoa para "Calendar" mantém o nome escolhido.
        let (explicit, explicitID, explicitDir) = Self.titledModel(storedTitle: "")
        defer { try? FileManager.default.removeItem(at: explicitDir) }
        #expect(explicit.renameItem(explicitID, to: "Calendar") == true)
        #expect(explicit.item(id: explicitID)?.titleSetByUser == true)
        #expect(explicit.updateCalendarEvent(itemID: explicitID, event: Self.event(), title: "Reunião") == true)
        #expect(explicit.item(id: explicitID)?.title == "Calendar")
        #expect(explicit.item(id: explicitID)?.appLink?.title == "Reunião")
    }

    @Test("Cartão renomeado no Mural guarda o título do Calendário só no snapshot")
    @MainActor
    func calendarTitleKeepsRenamedCard() {
        let (model, id, directory) = Self.titledModel(cardTitle: "Minha reunião")
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Reunião de planejamento") == true)
        #expect(model.item(id: id)?.title == "Minha reunião")
        #expect(model.item(id: id)?.appLink?.title == "Reunião de planejamento")
        #expect(
            model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Reunião de planejamento") == false,
            "o snapshot já tem esse título: nada a gravar")
    }

    @Test(
        "O mesmo título, com espaços nas pontas ou passando de 1 000 caracteres, não grava",
        arguments: [
            ("Reunião", "  Reunião \n"),
            (" Reunião ", "Reunião"),
            (String(repeating: "x", count: 1_000), String(repeating: "x", count: 1_500)),
        ])
    @MainActor
    func sameCalendarTitleWritesNothing(stored: String, incoming: String) {
        let (model, id, directory) = Self.titledModel(storedTitle: stored)
        defer { try? FileManager.default.removeItem(at: directory) }
        let before = model.item(id: id)
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: incoming) == false)
        #expect(model.item(id: id) == before)
    }

    @Test("Título diferente com mais de 1 000 caracteres grava exatamente os 1 000 primeiros, e a conferência seguinte não grava")
    @MainActor
    func longCalendarTitleIsCutAndWrittenOnce() {
        let (model, id, directory) = Self.titledModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        let incoming = String(repeating: "y", count: 1_500)
        let cut = String(repeating: "y", count: 1_000)
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: incoming) == true)
        #expect(model.item(id: id)?.appLink?.title == cut)
        #expect(model.item(id: id)?.title == cut, "o cartão que ninguém renomeou acompanha o corte")
        let written = model.item(id: id)
        #expect(
            model.updateCalendarEvent(itemID: id, event: Self.event(), title: incoming) == false,
            "o corte já está gravado: o mesmo título comprido não pode gravar de novo, vez após vez")
        #expect(model.item(id: id) == written)
    }

    @Test("Título vazio ou só com espaços é ignorado: o nome fica e o resto do evento ainda é gravado", arguments: ["", "   ", "\n\t"])
    @MainActor
    func emptyCalendarTitleIsIgnored(incoming: String) {
        let (model, id, directory) = Self.titledModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: incoming) == false)
        var moved = Self.event()
        moved.location = "Sala 9"
        #expect(model.updateCalendarEvent(itemID: id, event: moved, title: incoming) == true)
        #expect(model.item(id: id)?.appLink?.event?.location == "Sala 9")
        #expect(model.item(id: id)?.title == "Reunião")
        #expect(model.item(id: id)?.appLink?.title == "Reunião")
    }

    @Test("Mural só para ver: o título do Calendário não entra")
    @MainActor
    func readOnlyIgnoresCalendarTitle() {
        let (model, id, directory) = Self.titledModel()
        defer { try? FileManager.default.removeItem(at: directory) }
        model.isReadOnly = true
        let before = model.item(id: id)
        #expect(model.updateCalendarEvent(itemID: id, event: Self.event(), title: "Outro título") == false)
        #expect(model.item(id: id) == before)
    }
}
