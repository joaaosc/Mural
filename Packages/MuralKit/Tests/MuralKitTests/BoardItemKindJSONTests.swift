import Foundation
import Testing

@testable import MuralKit

@Suite("JSON do cartão com dados de tipo")
struct BoardItemKindJSONTests {
    static func full() -> BoardItem {
        var item = BoardItem(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!, kind: .link, title: "Tudo",
            createdAt: Date(timeIntervalSinceReferenceDate: 700_000_000))
        item.link = LinkInfo(url: URL(string: "https://example.com/a")!, pageTitle: "Página", siteName: "Site")
        item.reminder = ReminderSnapshot(identifier: "REM-1", title: "Comprar", dueHasTime: true, priority: 1, listTitle: "Casa")
        item.music = MusicSnapshot(kind: .song, catalogID: "123", title: "Faixa", subtitle: "Artista", trackCount: 3)
        item.contact = ContactSnapshot(
            givenName: "Ana", familyName: "Silva", phones: [.init(label: "casa", value: "123")], emails: [.init(value: "a@b.c")])
        item.fileReference = FileReferenceInfo(displayName: "doc.pdf", byteCount: 42, typeIdentifier: "com.adobe.pdf")
        item.appLink = AppLinkSnapshot(
            app: .shortcuts, url: URL(string: "https://www.icloud.com/shortcuts/abc")!, title: "Atalho")
        return item
    }

    static func plain() -> BoardItem {
        BoardItem(
            id: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!, kind: .text, title: "Nota",
            createdAt: Date(timeIntervalSinceReferenceDate: 700_000_001))
    }

    /// Os bytes abaixo foram gravados pelo código de ANTES de os seis campos irem para a caixa `kindData`: o teste passa igual nos dois.
    private static let fullJSON = #"""
        {"appLink":{"app":"shortcuts","title":"Atalho","url":"https://www.icloud.com/shortcuts/abc"},"contact":{"emails":[{"value":"a@b.c"}],"familyName":"Silva","givenName":"Ana","phones":[{"label":"casa","value":"123"}]},"createdAt":700000000,"fileReference":{"byteCount":42,"displayName":"doc.pdf","typeIdentifier":"com.adobe.pdf"},"id":"11111111-1111-4111-8111-111111111111","kind":"link","link":{"pageTitle":"Página","preview":{"pending":{}},"siteName":"Site","url":"https://example.com/a"},"music":{"catalogID":"123","kind":"song","subtitle":"Artista","title":"Faixa","trackCount":3},"position":{"x":0,"y":0},"reminder":{"dueHasTime":true,"identifier":"REM-1","isCompleted":false,"isMissing":false,"listTitle":"Casa","priority":1,"title":"Comprar"},"title":"Tudo"}
        """#
    private static let plainJSON = #"""
        {"createdAt":700000001,"id":"22222222-2222-4222-8222-222222222222","kind":"text","position":{"x":0,"y":0},"title":"Nota"}
        """#

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    @Test("O cartão com os seis campos de tipo grava exatamente os bytes de antes")
    func fullItemKeepsItsBytes() throws {
        #expect(String(decoding: try Self.encoder().encode(Self.full()), as: UTF8.self) == Self.fullJSON)
    }

    @Test("O cartão sem campos de tipo grava exatamente os bytes de antes")
    func plainItemKeepsItsBytes() throws {
        #expect(String(decoding: try Self.encoder().encode(Self.plain()), as: UTF8.self) == Self.plainJSON)
    }

    @Test("O JSON de antes é lido campo a campo, e regravado idêntico")
    func literalDecodesFieldByField() throws {
        let full = try JSONDecoder().decode(BoardItem.self, from: Data(Self.fullJSON.utf8))
        let expected = Self.full()
        #expect(full == expected)
        #expect(full.link == expected.link)
        #expect(full.reminder == expected.reminder)
        #expect(full.music == expected.music)
        #expect(full.contact == expected.contact)
        #expect(full.fileReference == expected.fileReference)
        #expect(full.appLink == expected.appLink)
        #expect(full.link?.pageTitle == "Página")
        #expect(full.reminder?.identifier == "REM-1")
        #expect(full.music?.title == "Faixa")
        #expect(full.contact?.givenName == "Ana")
        #expect(full.fileReference?.byteCount == 42)
        #expect(full.appLink?.app == .shortcuts)
        #expect(try Self.encoder().encode(full) == Data(Self.fullJSON.utf8))

        let plain = try JSONDecoder().decode(BoardItem.self, from: Data(Self.plainJSON.utf8))
        #expect(plain == Self.plain())
        #expect(plain.link == nil && plain.reminder == nil && plain.music == nil)
        #expect(plain.contact == nil && plain.fileReference == nil && plain.appLink == nil)
        #expect(try Self.encoder().encode(plain) == Data(Self.plainJSON.utf8))
    }
}
