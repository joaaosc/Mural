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

    @Test("música: tipo, título e link oficial, sem metadados legados de catálogo")
    func song() {
        let music = MusicSnapshot(
            kind: .song, url: URL(string: "https://music.apple.com/br/song/1"), title: "Bohemian Rhapsody", subtitle: "Queen",
            albumTitle: "A Night at the Opera", releaseDate: "1975-10-31", duration: 355)
        let result = parts(.music(music))
        #expect(result.prefix == "> ")
        #expect(result.text == "**Música** · [Bohemian Rhapsody](https://music.apple.com/br/song/1)")
        #expect(result.line == result.prefix + result.text)
    }

    @Test("música sem endereço sai só com o tipo e o título")
    func songWithoutArtist() {
        #expect(parts(.music(MusicSnapshot(kind: .song, title: "Faixa"))).text == "**Música** · Faixa")
    }

    @Test("álbum sai apenas com tipo, título e link, ignorando trackCount e subtitle legados")
    func albumWithTracks() {
        let music = MusicSnapshot(
            kind: .album, url: URL(string: "https://music.apple.com/br/album/2"), title: "Álbum X", subtitle: "Queen", trackCount: 12)
        let text = parts(.music(music)).text
        #expect(text == "**Álbum** · [Álbum X](https://music.apple.com/br/album/2)")
        #expect(!text.contains("Queen") && !text.contains("12 faixas"))
    }

    @Test("playlist e estação levam só o tipo e o título")
    func playlistAndStation() {
        #expect(parts(.music(MusicSnapshot(kind: .playlist, title: "Mix", subtitle: "Apple Music"))).text == "**Playlist** · Mix")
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

    @Test("Markdown de faixa inclui apenas tipo, título escapado e URL segura sem rastreio")
    func fullSongLine() throws {
        let url = try #require(URL(string: "https://music.apple.com/br/album/disco/1?i=2&utm_source=x"))
        let music = MusicSnapshot(
            kind: .song, catalogID: "2", libraryID: "interno", url: url, title: "[A]", subtitle: "B & C",
            albumTitle: "Disco | 1", artworkFile: "capa-local.jpg", releaseDate: "2026-07-09", duration: 3601)
        let result = NoteMarkdownCards.line(for: .music(music), title: music.title)
        #expect(result == "> **Música** · [\\[A\\]](https://music.apple.com/br/album/disco/1?i=2)")
        #expect(parts(.music(music)).text == "**Música** · [\\[A\\]](https://music.apple.com/br/album/disco/1?i=2)")
    }

    @Test("playlist particular sai só com tipo e título sem vazar identificador local nem metadados legados")
    func privatePlaylist() {
        let music = MusicSnapshot(kind: .playlist, libraryID: "interno", title: "Seleção", subtitle: "Curador", trackCount: 2)
        #expect(NoteMarkdownCards.line(for: .music(music), title: music.title) == "> **Playlist** · Seleção")
    }

    @Test("lembrete no Markdown limita-se ao título e ao estado, inclusive em linha")
    func minimalReminder() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let address = try #require(URL(string: "https://example.com/a(1)?utm_source=x"))
        let reminder = ReminderSnapshot(
            identifier: "interno", title: "# Rever", notes: "Páginas [1]\ne *2*", isCompleted: true, completionDate: date,
            priority: 1, listTitle: "A|B", url: address, isMissing: true)
        let result = NoteMarkdownCards.line(for: .reminder(reminder), title: reminder.title)
        #expect(result == "- [x] \\# Rever")
        let inline = NoteMarkdownCards.inlineText(for: .reminder(reminder), title: reminder.title)
        #expect(inline == "☑ " + result.dropFirst("- [x] ".count))
        #expect(parts(.reminder(reminder)).text == "\\# Rever — lista A\\|B")
    }

    @Test("URL de arquivo de lembrete não entra no Markdown")
    func privateReminderURL() {
        let reminder = ReminderSnapshot(identifier: "interno", title: "Tarefa", url: URL(filePath: "/pasta/privada"))
        #expect(NoteMarkdownCards.inlineText(for: .reminder(reminder), title: reminder.title) == "☐ Tarefa")
    }

    @Test("descrição de link entra como texto, sem abrir imagem nem interpretar marcação")
    func summaryAsPlainText() throws {
        let url = try #require(URL(string: "https://example.com"))
        let info = LinkInfo(
            url: url, pageTitle: "Guia", siteName: "Exemplo", summary: "Veja [aqui]\n*hoje*",
            remoteImageURL: url.appending(path: "preview.png"), iconFile: "ícone.png")
        #expect(
            NoteMarkdownCards.line(for: .link(info), title: "Guia")
                == "> **Link** · [Guia](https://example.com) — Exemplo · Veja \\[aqui\\] \\*hoje\\*")
        #expect(parts(.link(info)).text == "**Link** · [Guia](https://example.com) — Exemplo")
    }

    @Test("Link embutido sai no Markdown e no PDF com destino sem credenciais")
    func removesLinkCredentialsFromExportedDestination() throws {
        let url = try #require(URL(string: "https://demo:sample@example.com/guia?id=7#secao"))
        let card = EmbeddedCard.link(LinkInfo(url: url, pageTitle: "Guia", siteName: "Exemplo"))
        let expected = "**Link** · [Guia](https://example.com/guia?id=7#secao) — Exemplo"
        #expect(NoteMarkdownCards.line(for: card, title: "Guia") == "> " + expected)
        #expect(parts(card).text == expected)
    }

    @Test("contato no Markdown usa só o nome, sem telefone, e-mail, organização ou rótulo")
    func contactUntrustedAddresses() {
        let contact = ContactSnapshot(
            givenName: "Ana", organization: "Empresa", phones: [.init(label: "*Casa*", value: "555"), .init(value: "999")],
            emails: [.init(label: "Pessoal", value: "ana@example.com?bcc=outro@example.com"), .init(value: "trabalho@example.com")])
        let result = NoteMarkdownCards.line(for: .contact(contact), title: "Ana")
        #expect(result == "> **Contato** · Ana")
        #expect(NoteMarkdownCards.inlineText(for: .contact(contact), title: "Ana") == "**Contato** · Ana")
        #expect(!parts(.contact(contact)).text.contains("mailto:"))
    }

    @Test("detailLine segue igual depois de extrair o valor")
    func detailLineUnchanged() {
        #expect(MusicSnapshot(kind: .album, title: "A", trackCount: 1).detailLine == "Álbum · 1 faixa")
        #expect(MusicSnapshot(kind: .song, title: "A", duration: 61).detailLine == "Música · 1:01")
        #expect(MusicSnapshot(kind: .song, title: "A").detailLine == "Música")
        #expect(MusicSnapshot(kind: .station, title: "A").detailLine == "Estação")
    }

    @Test("Um link musical não publica credenciais nem rastreamento nos formatos de nota")
    func privateMusicURL() throws {
        let url = try #require(URL(string: "https://demo:sample@music.apple.com/br/album/1?i=2&utm_source=x"))
        let card = EmbeddedCard.music(MusicSnapshot(kind: .song, url: url, title: "Faixa"))
        for text in [parts(card).text, NoteMarkdownCards.line(for: card, title: "Faixa")] {
            #expect(text.contains("https://music.apple.com/br/album/1?i=2"))
            #expect(!text.contains("sample") && !text.contains("utm_source"))
        }
    }

    @Test("título de lembrete começando por # ou > não vira título nem citação")
    func reminderTitleMarker() {
        let heading = ReminderSnapshot(identifier: "1", title: "# Plano")
        let quote = ReminderSnapshot(identifier: "1", title: "> nota")
        #expect(parts(.reminder(heading)).text == "\\# Plano")
        #expect(parts(.reminder(quote)).text == "\\> nota")
    }
}
