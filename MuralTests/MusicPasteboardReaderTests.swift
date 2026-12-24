import AppKit
import MuralKit
import Testing

@testable import Mural

/// Cada teste usa uma área de transferência privada e dados sintéticos.
@MainActor
struct MusicPasteboardReaderTests {
    private static let urlName = NSPasteboard.PasteboardType("public.url-name")

    private func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("MuralTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    private static let albumJSON = """
        {"id":"111","type":"albums","href":"/v1/catalog/br/albums/111",
         "attributes":{"name":"Álbum de teste","artistName":"Artista de teste",
         "url":"https://music.apple.com/br/album/album-de-teste/111?l=en-GB",
         "artwork":{"url":"https://exemplo.com/{w}x{h}bb.{f}","bgColor":"112233"}}}
        """

    private static func plist(tracks: [String]) throws -> Data {
        var dictionary: [String: Any] = [:]
        for (index, name) in tracks.enumerated() {
            dictionary["\(index + 1)"] = ["Name": name, "Artist": "Artista de teste", "Track Number": index + 1]
        }
        return try PropertyListSerialization.data(fromPropertyList: ["Tracks": dictionary], format: .xml, options: 0)
    }

    private func item(_ pairs: [(NSPasteboard.PasteboardType, Data)]) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, data) in pairs { item.setData(data, forType: type) }
        return item
    }

    @Test("Álbum em genericmusicitem vira um rascunho enxuto sem metadados nem URLs de capa")
    func albumJSON() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([item([(MusicPasteboardReader.genericItemType, Data(Self.albumJSON.utf8))])])

        let drafts = MusicPasteboardReader.drafts(from: pasteboard)

        #expect(drafts.count == 1)
        #expect(drafts[0].snapshot.kind == .album)
        #expect(drafts[0].snapshot.title == "Álbum de teste")
        #expect(drafts[0].snapshot.subtitle == nil && drafts[0].snapshot.artworkTemplate == nil && drafts[0].snapshot.backgroundHex == nil)
        #expect(MusicPasteboardReader.containsMusic(pasteboard))
    }

    @Test("Faixa no plist lê apenas identidade e título, ignorando metadados de catálogo")
    func trackFromPlist() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([
            item([
                (MusicPasteboardReader.trackMetadataType, try Self.plist(tracks: ["Faixa de teste"]))
            ])
        ])

        let drafts = MusicPasteboardReader.drafts(from: pasteboard)

        #expect(drafts.map(\.snapshot.title) == ["Faixa de teste"])
        #expect(drafts[0].snapshot.subtitle == nil)
    }

    @Test("Plist com duas faixas lê ambas na ordem")
    func twoTracks() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([
            item([
                (MusicPasteboardReader.trackMetadataType, try Self.plist(tracks: ["Faixa A", "Faixa B"]))
            ])
        ])

        let drafts = MusicPasteboardReader.drafts(from: pasteboard)

        #expect(drafts.map(\.snapshot.title) == ["Faixa A", "Faixa B"])
    }

    @Test("Nome de playlist vira playlist própria")
    func playlistName() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([item([(MusicPasteboardReader.playlistNameType, Data("Lista de teste".utf8))])])

        let drafts = MusicPasteboardReader.drafts(from: pasteboard)

        #expect(drafts.map(\.snapshot.libraryPlaylistName) == ["Lista de teste"])
        #expect(drafts.map(\.snapshot.kind) == [.playlist])
    }

    @Test("Dois itens repetidos viram um")
    func duplicatesAreMerged() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let data = Data(Self.albumJSON.utf8)
        pasteboard.writeObjects([
            item([(MusicPasteboardReader.genericItemType, data)]), item([(MusicPasteboardReader.genericItemType, data)]),
        ])

        #expect(MusicPasteboardReader.drafts(from: pasteboard).count == 1)
    }

    @Test("Link music.apple.com com public.url-name vira música com o título")
    func appleMusicLink() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let link = NSPasteboardItem()
        link.setString("https://music.apple.com/br/album/album-de-teste/111?l=en-GB", forType: .URL)
        link.setString("Título do link", forType: Self.urlName)
        pasteboard.writeObjects([link])

        let drafts = MusicPasteboardReader.drafts(from: pasteboard)

        #expect(drafts.map(\.snapshot.title) == ["Título do link"])
        #expect(drafts.map(\.snapshot.kind) == [.album])
        #expect(MusicPasteboardReader.containsMusic(pasteboard))
    }

    @Test("Links misturados (um do Apple Music e um comum) não viram música")
    func mixedLinks() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let music = NSPasteboardItem()
        music.setString("https://music.apple.com/br/album/album-de-teste/111", forType: .URL)
        let other = NSPasteboardItem()
        other.setString("https://exemplo.com/pagina", forType: .URL)
        pasteboard.writeObjects([music, other])

        #expect(MusicPasteboardReader.drafts(from: pasteboard).isEmpty)
        #expect(!MusicPasteboardReader.containsMusic(pasteboard))
    }

    @Test("Sem nada do Música devolve vazio")
    func nothingFromMusic() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        #expect(MusicPasteboardReader.drafts(from: pasteboard).isEmpty)
        #expect(!MusicPasteboardReader.containsMusic(pasteboard))

        pasteboard.setString("texto qualquer", forType: .string)
        #expect(MusicPasteboardReader.drafts(from: pasteboard).isEmpty)
        #expect(!MusicPasteboardReader.containsMusic(pasteboard))
    }

    @Test("containsMusic só olha os tipos: dados inválidos do Música ainda contam")
    func containsMusicLooksAtTypesOnly() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([item([(MusicPasteboardReader.genericItemType, Data("lixo".utf8))])])

        #expect(MusicPasteboardReader.containsMusic(pasteboard))
        #expect(MusicPasteboardReader.drafts(from: pasteboard).isEmpty)
    }

    @Test("Os tipos do Música que o Colar usa estão importados no Info.plist do app")
    func pasteTypesAreImported() throws {
        let declarations = try #require(
            Bundle.main.infoDictionary?["UTImportedTypeDeclarations"] as? [[String: Any]])
        let imported = Set(declarations.compactMap { $0["UTTypeIdentifier"] as? String })

        #expect(Set(MusicPasteboardReader.dropTypeIdentifiers).isSubset(of: imported))
    }
}
