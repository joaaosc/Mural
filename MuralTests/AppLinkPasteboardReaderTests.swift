import AppKit
import MuralKit
import Testing

@testable import Mural

/// Leitura dos links de apps da Apple da área de transferência. Cada teste usa uma área privada.
@MainActor
struct AppLinkPasteboardReaderTests {
    private static let urlName = NSPasteboard.PasteboardType("public.url-name")
    private static let urlsWithTitles = NSPasteboard.PasteboardType("WebURLsWithTitlesPboardType")

    private static func addressItem(_ address: String, name: String? = nil, text: String? = nil) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(address, forType: .URL)
        if let name { item.setString(name, forType: urlName) }
        if let text { item.setString(text, forType: .string) }
        return item
    }

    @Test("public.url com public.url-name vira cartão de app com o nome; o texto repetido não duplica")
    func urlWithName() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        fixture.write(
            Self.addressItem("applenotes:note/1A2B", name: "Compras", text: "applenotes:note/1A2B"),
            Self.addressItem("https://maps.apple.com/?ll=1,2&q=Padaria"))

        let drafts = AppLinkPasteboardReader.drafts(from: fixture.pasteboard)

        // O Notas não cria cartão: o link dele fica de fora e não derruba o do Mapas.
        #expect(drafts.map(\.app) == [.maps])
        #expect(drafts.map(\.title) == ["Padaria"])
    }

    @Test("Link do Notas (applenotes: ou icloud.com/notes) não vira cartão de app")
    func notesLinksAreNotCards() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        fixture.write(Self.addressItem("https://www.icloud.com/notes/abc"))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
        fixture.write(Self.addressItem("applenotes:note/1"))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
    }

    @Test("Endereços com títulos e texto com um endereço por linha também valem")
    func legacyTypeAndText() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        fixture.pasteboard.setString("shortcuts://run-shortcut?name=Foco\n\nweather://?lat=1&lng=2&city=Rio", forType: .string)
        fixture.addLegacy([["https://www.icloud.com/shortcuts/abc"], ["Ligar"]], forType: Self.urlsWithTitles)

        let drafts = AppLinkPasteboardReader.drafts(from: fixture.pasteboard)

        #expect(drafts.map(\.title) == ["Ligar", "Foco", "Rio"])
    }

    @Test("Com um link comum no meio, nada vira cartão de app: o colar segue como link")
    func mixedWithWebLinkReturnsNothing() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        fixture.write(Self.addressItem("applenotes:note/1"), Self.addressItem("https://example.com/pagina"))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)

        fixture.pasteboard.clearContents()
        fixture.pasteboard.setString("applenotes:note/1\nhttps://example.com", forType: .string)
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
    }

    @Test("Link da Open Library sem título segue como link comum; com o título no endereço ou ao lado, vira cartão de livro")
    func openLibraryNeedsTitle() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        fixture.write(Self.addressItem("https://openlibrary.org/works/OL1003040W"))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
        fixture.write(Self.addressItem("https://openlibrary.org/works/OL1003040W/Dom_Casmurro"))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).map(\.title) == ["Dom Casmurro"])
        // O Safari grava também o endereço como texto, sem o título.
        let address = "https://openlibrary.org/works/OL1003040W"
        fixture.write(Self.addressItem(address, name: "Dom Casmurro", text: address))
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).map(\.title) == ["Dom Casmurro"])
    }

    @Test("Texto comum e área vazia não geram nada")
    func plainTextIsIgnored() {
        let fixture = LinkImportFixture()
        defer { fixture.tearDown() }
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
        fixture.pasteboard.setString("ver applenotes:note/1 depois", forType: .string)
        #expect(AppLinkPasteboardReader.drafts(from: fixture.pasteboard).isEmpty)
    }
}
