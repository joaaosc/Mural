import Foundation
import Testing

@testable import MuralKit

@Suite("Reconhecimento dos links de apps da Apple")
struct AppLinkClassifierTests {
    private func classify(_ text: String, title: String? = nil) throws -> AppLinkDraft? {
        AppLinkClassifier.classify(try #require(URL(string: text)), title: title)
    }

    // MARK: Notas

    @Test("Link do Notas, com e sem o nome que veio junto")
    func notes() throws {
        let titled = try #require(try classify("applenotes:note/1A2B3C?ownerIdentifier=x", title: "  Compras  "))
        #expect(titled.app == .notes && titled.title == "Compras")
        #expect(try classify("notes://showNote?identifier=1")?.title == "Nota")
        #expect(try classify("applenotes:note/1")?.snapshot.title == "Nota")
    }

    @Test("Nota compartilhada pelo iCloud")
    func iCloudNotes() throws {
        let draft = try #require(try classify("https://www.icloud.com/notes/0abcDEF#Lista"))
        #expect(draft.app == .notes && draft.title == "Nota")
        #expect(try classify("https://icloud.com/notes/0abc")?.app == .notes)
    }

    // MARK: Atalhos

    @Test("Atalho para rodar ou abrir, com o nome decodificado")
    func shortcuts() throws {
        let run = try #require(try classify("shortcuts://run-shortcut?name=Modo%20Foco"))
        #expect(run.app == .shortcuts && run.title == "Modo Foco")
        let open = try #require(try classify("shortcuts://open-shortcut?name=Di%C3%A1rio"))
        #expect(open.title == "Diário")
        #expect(try classify("shortcuts://run-shortcut") == nil, "sem nome não há atalho")
        #expect(try classify("shortcuts://gallery") == nil)
    }

    @Test("Atalho compartilhado pelo iCloud")
    func iCloudShortcuts() throws {
        let draft = try #require(try classify("https://www.icloud.com/shortcuts/abc123"))
        #expect(draft.app == .shortcuts && draft.title == "Atalho do iCloud")
        #expect(try classify("https://www.icloud.com/shortcuts/abc123", title: "Ligar")?.title == "Ligar")
        #expect(try classify("https://www.icloud.com/photos/abc") == nil)
    }

    // MARK: Mapas

    @Test("Mapas no formato unificado: classifica sem persistir place nem subtitle")
    func mapsUnified() throws {
        let draft = try #require(
            try classify(
                "https://maps.apple.com/place?coordinate=-22.9519,-43.2105&name=Cristo%20Redentor&address=Parque%20Nacional%20da%20Tijuca"
            ))
        #expect(draft.app == .maps && draft.title == "Cristo Redentor" && draft.titleSetByUser)
        #expect(draft.place == nil && draft.subtitle == nil)
        #expect(draft.map == AppLinkMap(origin: .userProvided))
    }

    @Test("Mapas nos formatos antigos: ll, q e place-id sem persistir place nem subtitle")
    func mapsLegacy() throws {
        let ll = try #require(try classify("https://maps.apple.com/?ll=48.8584,2.2945&q=Torre%20Eiffel"))
        #expect(ll.title == "Torre Eiffel" && ll.place == nil && ll.subtitle == nil && ll.titleSetByUser)

        let search = try #require(try classify("https://maps.apple.com/?q=padaria"))
        #expect(search.title == "padaria" && search.place == nil && search.titleSetByUser)

        let placeID = try #require(try classify("https://maps.apple.com/place?place-id=I1234&name=Caf%C3%A9&coordinate=1,2"))
        #expect(placeID.title == "Mapas" && placeID.place == nil && !placeID.titleSetByUser)
        #expect(placeID.url.absoluteString == "https://maps.apple.com/place?place-id=I1234")
        #expect(placeID.map == AppLinkMap(origin: .applePlaceID, placeID: "I1234"))

        let outOfRange = try #require(try classify("https://maps.apple.com/?ll=91,10"))
        #expect(outOfRange.place == nil && outOfRange.title == "Mapas" && !outOfRange.titleSetByUser)
    }

    @Test("Link curto de Mapas é reconhecido sem lugar")
    func mapsShort() throws {
        let draft = try #require(try classify("https://maps.apple/p/AbC123"))
        #expect(draft.app == .maps && draft.place == nil && draft.title == "Mapas" && draft.map == AppLinkMap(origin: .userProvided))
        #expect(try classify("https://maps.apple/x/AbC123") == nil)
    }

    // MARK: Tempo e Calendário

    @Test("Tempo pelo site e pelo esquema, com coordenadas e cidade")
    func weather() throws {
        let web = try #require(try classify("https://weather.apple.com/?lat=-23.55&lng=-46.63&city=S%C3%A3o%20Paulo"))
        #expect(web.app == .weather && web.title == "São Paulo")
        #expect(web.place == PlaceInfo(latitude: -23.55, longitude: -46.63, name: "São Paulo"))

        let scheme = try #require(try classify("weather://?latitude=40.7&longitude=-74.0&name=Nova%20York"))
        #expect(scheme.app == .weather && scheme.title == "Nova York" && scheme.place?.longitude == -74.0)
        #expect(try classify("weather://")?.title == "Tempo")
    }

    @Test("Calendário por ical e webcal, sem evento")
    func calendar() throws {
        let ical = try #require(try classify("ical://ekevent/ABC?method=show"))
        #expect(ical.app == .calendar && ical.snapshot.event == nil)
        #expect(try classify("webcal://example.com/feriados.ics")?.app == .calendar)
    }

    // MARK: Livros

    @Test("Link do Livros: o número da loja sai do endereço, e o título é o que veio junto ou o nome do app")
    func books() throws {
        let draft = try #require(try classify("https://books.apple.com/br/book/dom-casmurro/id1234567890?mt=11"))
        #expect(draft.app == .books && draft.title == "Livros")
        #expect(draft.book == AppLinkBook(storeID: "1234567890"))
        #expect(draft.snapshot.book?.storeID == "1234567890")
        #expect(try classify("https://books.apple.com/us/audiobook/x/id42", title: "Casmurro")?.title == "Casmurro")
        // Sem o número no fim, o link ainda é do Livros (abre a página), só que sem `book`.
        let bare = try #require(try classify("https://books.apple.com/br/"))
        #expect(bare.app == .books && bare.book == nil)
        #expect(try classify("https://books.apple.com/br/book/x/idabc")?.book == nil, "número que não é só dígitos")
    }

    @Test(
        "O Livros só vale em https e no host exato",
        arguments: [
            "http://books.apple.com/br/book/x/id1", "https://books.apple.com.evil.com/br/book/x/id1",
            "https://evil.com/books.apple.com/id1", "https://book.apple.com/br/book/x/id1", "ibooks://assetid/1",
        ])
    func booksRejects(_ text: String) throws {
        #expect(try classify(text) == nil)
    }

    @Test("Referência da Open Library: obra e edição viram cartão de livro")
    func openLibraryBooks() throws {
        let work = try #require(try classify("https://openlibrary.org/works/OL1003040W", title: "Dom Casmurro"))
        #expect(work.app == .books && work.title == "Dom Casmurro" && work.book == nil)
        #expect(AppLinkClassifier.isOpenLibraryBookURL(work.url))

        let slugged = try #require(try classify("https://www.openlibrary.org/works/OL1003040W/Dom_Casmurro"))
        #expect(slugged.app == .books && slugged.title == "Dom Casmurro")

        let edition = try #require(try classify("https://openlibrary.org/books/OL123456M"))
        #expect(edition.app == .books)
        #expect(AppLinkClassifier.isOpenLibraryBookURL(edition.url))
    }

    @Test("Livro da Open Library sem título no endereço é reconhecido, para virar link comum em vez de um cartão chamado Livros")
    func untitledOpenLibraryBook() throws {
        func isUntitled(_ text: String) throws -> Bool { AppLinkClassifier.isUntitledOpenLibraryBook(try #require(URL(string: text))) }
        #expect(try isUntitled("https://openlibrary.org/works/OL1003040W"))
        #expect(try !isUntitled("https://openlibrary.org/works/OL1003040W/Dom_Casmurro"))
        #expect(try !isUntitled("https://exemplo.test/works/OL1003040W"))
    }

    @Test(
        "Open Library só classifica páginas válidas de obra ou edição em https",
        arguments: [
            "http://openlibrary.org/works/OL1003040W", "https://openlibrary.org/account/login",
            "https://openlibrary.org/works/OL1003040M", "https://openlibrary.org/books/OL1003040W",
            "https://openlibrary.org/works/OLabcW", "https://openlibrary.org/works/OLW",
            "https://openlibrary.org:8443/works/OL1003040W", "https://u:p@openlibrary.org/works/OL1003040W",
            "https://openlibrary.org.evil.test/works/OL1003040W",
            "https://openlibrary.org/works/OL1003040W/../../account/login",
            "https://openlibrary.org/works/OL1003040W/%2e%2e", "https://openlibrary.org/works/OL1003040W/a/b",
        ])
    func openLibraryRejects(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(!AppLinkClassifier.isOpenLibraryBookURL(url))
        #expect(try classify(text) == nil)
    }

    // MARK: Recusas e tetos

    @Test(
        "Recusa o que não é link de app",
        arguments: [
            "http://maps.apple.com/?q=x", "https://example.com/notes", "javascript:alert(1)", "file:///Users/a/b.txt",
            "https://maps.apple.com.evil.com/?q=x", "https://evil.com/maps.apple.com", "https://music.apple.com/br/album/x/1",
            "https://www.icloud.com.evil.com/notes/x", "mailto:a@b.com",
        ])
    func rejects(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(AppLinkClassifier.classify(url) == nil)
        #expect(!AppLinkClassifier.isAppLink(url))
    }

    @Test("Título passa de 200 caracteres: cortado com reticências; endereço não é persistido em Mapas")
    func textsAreClipped() throws {
        let longName = String(repeating: "a", count: 300)
        let longAddress = String(repeating: "r", count: 900)
        let draft = try #require(try classify("https://maps.apple.com/?q=\(longName)&address=\(longAddress)"))
        #expect(draft.title?.count == 200 && draft.title?.hasSuffix("…") == true)
        #expect(draft.subtitle == nil)
    }
}
