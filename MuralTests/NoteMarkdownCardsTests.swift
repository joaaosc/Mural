import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Texto dos cartões na exportação em Markdown")
@MainActor
struct NoteMarkdownCardsTests {
    private func parts(_ card: EmbeddedCard) -> NoteMarkdownCards.Parts {
        NoteMarkdownCards.parts(for: card, title: card.title)
    }

    @Test("música: título com link, artista, álbum, ano e duração")
    func song() {
        let music = MusicSnapshot(
            kind: .song, url: URL(string: "https://music.apple.com/br/song/1"), title: "Bohemian Rhapsody", subtitle: "Queen",
            albumTitle: "A Night at the Opera", releaseDate: "1975-10-31", duration: 355)
        let result = parts(.music(music))
        #expect(result.prefix == "> ")
        #expect(
            result.text
                == "**Música** · [Bohemian Rhapsody](https://music.apple.com/br/song/1) — Queen · A Night at the Opera · 1975 · 5:55")
        #expect(result.line == result.prefix + result.text)
    }

    @Test("música sem artista nem detalhes sai só com o tipo e o título")
    func songWithoutArtist() {
        #expect(parts(.music(MusicSnapshot(kind: .song, title: "Faixa"))).text == "**Música** · Faixa")
    }

    @Test("álbum com faixas não repete o tipo")
    func albumWithTracks() {
        let music = MusicSnapshot(
            kind: .album, url: URL(string: "https://music.apple.com/br/album/2"), title: "Álbum X", subtitle: "Queen", trackCount: 12)
        let text = parts(.music(music)).text
        #expect(text == "**Álbum** · [Álbum X](https://music.apple.com/br/album/2) — Queen · 12 faixas")
        #expect(!text.contains("Álbum · Álbum"))
    }

    @Test("playlist e estação levam só o nome do tipo")
    func playlistAndStation() {
        #expect(
            parts(.music(MusicSnapshot(kind: .playlist, title: "Mix", subtitle: "Apple Music"))).text == "**Playlist** · Mix — Apple Music")
        #expect(parts(.music(MusicSnapshot(kind: .station, title: "Rádio"))).text == "**Estação** · Rádio")
    }

    @Test("endereço que não é do Apple Music vira só texto, e o título é escapado")
    func musicUnsafeAddress() {
        let music = MusicSnapshot(kind: .song, url: URL(string: "https://example.com/x"), title: "*NSYNC & [co]")
        #expect(parts(.music(music)).text == "**Música** · \\*NSYNC \\& \\[co\\]")
    }

    @Test("lembrete: caixa, data absoluta e lista")
    func reminder() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        let withTime = ReminderSnapshot(identifier: "1", title: "Pão", dueDate: due, dueHasTime: true, listTitle: "Casa")
        let dayOnly = ReminderSnapshot(identifier: "1", title: "Pão", dueDate: due, dueHasTime: false, listTitle: "Casa")
        #expect(parts(.reminder(withTime)).prefix == "- [ ] ")
        #expect(
            parts(.reminder(withTime)).text == "Pão — até \(due.formatted(date: .numeric, time: .shortened)), lista Casa")
        #expect(parts(.reminder(dayOnly)).text == "Pão — até \(due.formatted(date: .numeric, time: .omitted)), lista Casa")
    }

    @Test("lembrete concluído usa [x] e sem data nem lista sai só com o título")
    func reminderCompletedAndBare() {
        let done = ReminderSnapshot(identifier: "1", title: "Pão", isCompleted: true)
        #expect(parts(.reminder(done)).prefix == "- [x] ")
        #expect(parts(.reminder(done)).text == "Pão")
    }

    @Test("link: título com endereço sem rastreio e o site")
    func link() {
        let info = LinkInfo(url: URL(string: "https://www.apple.com/mac?utm_source=x&a=1")!, pageTitle: "Mac")
        let result = parts(.link(info))
        #expect(result.prefix == "> ")
        #expect(result.text == "**Link** · [Mac](https://www.apple.com/mac?a=1) — apple.com")
        let named = LinkInfo(url: URL(string: "https://apple.com/mac")!, pageTitle: "Mac", siteName: "Apple")
        #expect(parts(.link(named)).text == "**Link** · [Mac](https://apple.com/mac) — Apple")
    }

    @Test("link de esquema inseguro vira texto, sem endereço")
    func linkUnsafeScheme() {
        let info = LinkInfo(url: URL(string: "javascript:alert(1)")!, pageTitle: "Clique")
        let text = parts(.link(info)).text
        #expect(text.hasPrefix("**Link** · Clique"))
        #expect(!text.contains("]("))
    }

    @Test("contato só com nome")
    func contactNameOnly() {
        let contact = ContactSnapshot(givenName: "Ana", familyName: "Souza")
        #expect(parts(.contact(contact)).text == "**Contato** · Ana Souza")
    }

    @Test("contato com empresa, telefone e e-mail com link")
    func contactFull() {
        let contact = ContactSnapshot(
            givenName: "Ana", organization: "Acme & Cia", phones: [LabeledValue(value: "555-0100")],
            emails: [LabeledValue(value: "ana@example.com")])
        #expect(parts(.contact(contact)).text == "**Contato** · Ana — Acme \\& Cia · 555-0100 · [ana@example.com](mailto:ana@example.com)")
    }

    @Test("contato sem nome usa a empresa e não a repete")
    func contactOrganizationAsName() {
        let contact = ContactSnapshot(organization: "Acme")
        #expect(parts(.contact(contact)).text == "**Contato** · Acme")
    }

    @Test("o título escolhido pela exportação vale no lugar do título do cartão")
    func chosenTitleWins() {
        let music = MusicSnapshot(kind: .song, title: "Faixa")
        #expect(NoteMarkdownCards.line(for: .music(music), title: "Outro") == "> **Música** · Outro")
    }

    @Test("detailLine segue igual depois de extrair o valor")
    func detailLineUnchanged() {
        #expect(MusicSnapshot(kind: .album, title: "A", trackCount: 1).detailLine == "Álbum · 1 faixa")
        #expect(MusicSnapshot(kind: .song, title: "A", duration: 61).detailLine == "Música · 1:01")
        #expect(MusicSnapshot(kind: .song, title: "A").detailLine == "Música")
        #expect(MusicSnapshot(kind: .station, title: "A").detailLine == "Estação")
    }
}
