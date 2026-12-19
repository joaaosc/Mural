import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Abrir no Música")
@MainActor
struct MusicOpenerTests {
    private let link = URL(string: "https://music.apple.com/br/album/x/1")!
    private let app = URL(fileURLWithPath: "/System/Applications/Music.app")

    @Test("O selo identifica o item do catálogo, inclusive a faixa no endereço do álbum")
    func badgeMatchesItem() {
        let song = URL(string: "https://music.apple.com/br/album/x/1?i=42")!
        #expect(MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .album, url: link, title: "A")))
        #expect(MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .song, catalogID: "42", url: song, title: "A")))
        #expect(!MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .song, catalogID: "1", url: song, title: "A")))
        #expect(!MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .album, url: song, title: "A")))
    }

    @Test("O selo não substitui o comando genérico de abertura")
    func badgeRequiresItemLink() {
        for url in [nil, URL(string: "https://music.apple.com/"), URL(string: "http://music.apple.com/br/album/x/1")] {
            #expect(!MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .album, url: url, title: "A")))
        }
        let credentials = URL(string: "https://user@music.apple.com/br/album/x/1")!
        #expect(!MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .album, url: credentials, title: "A")))
        let station = URL(string: "https://music.apple.com/us/station/x/ra.123")!
        #expect(!MusicOpener.showsListenBadge(for: MusicSnapshot(kind: .station, url: station, title: "A")))
    }

    @Test("Com endereço e app, abre o endereço no app")
    func urlInApp() {
        let music = MusicSnapshot(kind: .album, url: link, title: "A")
        #expect(MusicOpener.target(for: music, musicAppURL: app) == .urlInMusicApp(link, app: app))
    }

    @Test("Sem endereço, abre só o app")
    func appOnly() {
        let music = MusicSnapshot(kind: .playlist, title: "A")
        #expect(MusicOpener.target(for: music, musicAppURL: app) == .musicApp(app))
    }

    @Test("Sem o app, abre o endereço no navegador")
    func browserFallback() {
        let music = MusicSnapshot(kind: .album, url: link, title: "A")
        #expect(MusicOpener.target(for: music, musicAppURL: nil) == .browser(link))
    }

    @Test("Sem endereço nem app, não abre nada")
    func nothing() {
        #expect(MusicOpener.target(for: MusicSnapshot(kind: .song, title: "A"), musicAppURL: nil) == .nothing)
    }

    @Test("Endereço que não é do Apple Music é ignorado")
    func untrustedURL() {
        let evil = URL(string: "smb://servidor/pasta")!
        let music = MusicSnapshot(kind: .album, url: evil, title: "A")
        #expect(MusicOpener.target(for: music, musicAppURL: app) == .musicApp(app))
        #expect(MusicOpener.target(for: music, musicAppURL: nil) == .nothing)
    }
}
