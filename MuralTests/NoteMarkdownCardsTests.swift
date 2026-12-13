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

    @Test("Markdown de faixa inclui todos os campos musicais, data completa e URL segura sem rastreio")
    func fullSongLine() throws {
        let url = try #require(URL(string: "https://music.apple.com/br/album/disco/1?i=2&utm_source=x"))
        let music = MusicSnapshot(
            kind: .song, catalogID: "2", libraryID: "interno", url: url, title: "[A]", subtitle: "B & C",
            albumTitle: "Disco | 1", artworkFile: "capa-local.jpg", releaseDate: "2026-07-09", duration: 3601)
        let result = NoteMarkdownCards.line(for: .music(music), title: music.title)
        #expect(
            result
                == "> **Música** · [\\[A\\]](https://music.apple.com/br/album/disco/1?i=2) — B \\& C · Disco \\| 1 · 2026-07-09 · 1:00:01")
        #expect(parts(.music(music)).text.hasSuffix(" · 2026 · 1:00:01"))
    }

    @Test("playlist particular conserva curador e contagem disponíveis sem vazar identificador local")
    func privatePlaylist() {
        let music = MusicSnapshot(kind: .playlist, libraryID: "interno", title: "Seleção", subtitle: "Curador", trackCount: 2)
        #expect(NoteMarkdownCards.line(for: .music(music), title: music.title) == "> **Playlist** · Seleção — Curador · 2 faixas")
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

    // MARK: Completar a música

    private let cardID = UUID(uuidString: "5B0F4C2E-8C0B-4B1F-9D75-3E1A7F2A9C01")!

    private func note(with music: MusicSnapshot, text: String? = nil) -> BoardItem {
        BoardItem(
            kind: .text, title: "", text: text ?? NoteImageMarkup.cardLine(id: cardID, title: music.title),
            attachments: [
                NoteAttachment(
                    fileName: NoteImageMarkup.cardAttachmentName(for: cardID), pixelWidth: 0, pixelHeight: 0, card: .music(music))
            ])
    }

    @Test("música pobre com id é completada pelo catálogo e mantém o endereço e a loja do cartão")
    func completesPoorMusic() async {
        let url = URL(string: "https://music.apple.com/br/song/2")
        let poor = MusicSnapshot(kind: .song, catalogID: "2", storefront: "br", url: url, title: "Faixa Inventada")
        let fake = FakeMusic(arguments: [])
        let result = await NoteMarkdownCards.completedMusic(in: note(with: poor), using: fake)
        #expect(fake.lookupCalls.count == 1)
        #expect(result[poor]?.subtitle == "Artista")
        #expect(result[poor]?.duration == 180)
        #expect(result[poor]?.url == url)
        #expect(result[poor]?.storefront == "br")
    }

    @Test("parágrafo que é só um endereço do Apple Music também é consultado")
    func completesAddressParagraph() async throws {
        let address = try #require(URL(string: "https://music.apple.com/br/song/faixa-inventada/2"))
        let poor = try #require(AppleMusicLink.snapshot(from: address))
        let item = BoardItem(kind: .text, title: "", text: "Ouça:\n\n\(address.absoluteString)\n")
        let fake = FakeMusic(arguments: [])
        let result = await NoteMarkdownCards.completedMusic(in: item, using: fake)
        #expect(result[poor]?.subtitle == "Artista")
        #expect(fake.lookupCalls.count == 1)
    }

    @Test("música que já tem artista não é consultada")
    func completeMusicIsNotLookedUp() async {
        let full = MusicSnapshot(kind: .song, catalogID: "2", title: "Faixa Inventada", subtitle: "Quem")
        let fake = FakeMusic(arguments: [])
        let result = await NoteMarkdownCards.completedMusic(in: note(with: full), using: fake)
        #expect(result.isEmpty)
        #expect(fake.lookupCalls.isEmpty)
    }

    @Test("o catálogo preenche só as lacunas do cartão")
    func preservesStoredMetadata() async {
        let poor = MusicSnapshot(
            kind: .song, catalogID: "2", title: "Minha edição", subtitle: " ", albumTitle: "Ao vivo", releaseDate: "1990-12-01",
            duration: 195)
        let result = await NoteMarkdownCards.completedMusic(in: note(with: poor), using: FakeMusic(arguments: []))
        #expect(result[poor]?.subtitle == "Artista")
        #expect(result[poor]?.releaseDate == "1990-12-01")
        #expect(result[poor]?.albumTitle == "Ao vivo")
        #expect(result[poor]?.duration == 195)
    }

    @Test("bloquear a rede impede a primeira consulta ou interrompe o restante da sequência")
    func consentIsCheckedForEveryLookup() async {
        let fake = FakeMusic(arguments: [])
        let item = BoardItem(kind: .text, title: "", text: "https://music.apple.com/br/song/2\n\nhttps://music.apple.com/br/song/3")
        let denied = await NoteMarkdownCards.completedMusic(in: item, using: fake, isAllowed: { false })
        #expect(denied.isEmpty)
        #expect(fake.lookupCalls.isEmpty)
        _ = await NoteMarkdownCards.completedMusic(in: item, using: fake, isAllowed: { fake.lookupCalls.isEmpty })
        #expect(fake.lookupCalls.map(\.catalogID) == ["2"])
        #expect(fake.requestAccessCount == 0)
    }

    @Test("cancelamento antes da primeira consulta não toca no catálogo")
    func cancelledBeforeStart() async {
        let fake = FakeMusic(arguments: [])
        let item = note(with: MusicSnapshot(kind: .song, catalogID: "2", title: "Faixa"))
        let task = Task { @MainActor in
            await NoteMarkdownCards.completedMusic(in: item, using: fake)
        }
        task.cancel()
        #expect(await task.value.isEmpty)
        #expect(fake.lookupCalls.isEmpty)
    }

    @Test("estoura o prazo e cai para o que o cartão tinha")
    func deadlineFallsBack() async {
        let poor = MusicSnapshot(kind: .song, catalogID: "2", title: "Faixa Inventada")
        let fake = FakeMusic(arguments: [])
        fake.lookupDelay = .milliseconds(400)
        let result = await NoteMarkdownCards.completedMusic(in: note(with: poor), using: fake, limit: .milliseconds(30))
        #expect(result.isEmpty)
        #expect(fake.lookupCalls.count == 1)
    }

    @Test("sem permissão concedida não consulta nem pede permissão")
    func noPermissionNoLookup() async {
        let poor = MusicSnapshot(kind: .song, catalogID: "2", title: "Faixa Inventada")
        let fake = FakeMusic(arguments: ["-fakeMusicDenied"])
        let result = await NoteMarkdownCards.completedMusic(in: note(with: poor), using: fake)
        #expect(result.isEmpty)
        #expect(fake.lookupCalls.isEmpty)
        #expect(fake.requestAccessCount == 0)
    }

    @Test("estação não é consultada e id que o catálogo não tem deixa tudo como estava")
    func stationAndUnknownID() async {
        let station = MusicSnapshot(kind: .station, catalogID: "ra.1", title: "Rádio")
        let unknown = MusicSnapshot(kind: .song, catalogID: "999", title: "Sumida")
        let fake = FakeMusic(arguments: [])
        #expect(await NoteMarkdownCards.completedMusic(in: note(with: station), using: fake).isEmpty)
        #expect(await NoteMarkdownCards.completedMusic(in: note(with: unknown), using: fake).isEmpty)
    }

    @Test("título de lembrete começando por # ou > não vira título nem citação")
    func reminderTitleMarker() {
        let heading = ReminderSnapshot(identifier: "1", title: "# Plano")
        let quote = ReminderSnapshot(identifier: "1", title: "> nota")
        #expect(parts(.reminder(heading)).text == "\\# Plano")
        #expect(parts(.reminder(quote)).text == "\\> nota")
    }

    @Test("depois do teto total não começa consulta nova")
    func totalLimitStopsNewLookups() async {
        let text = (1...5).map { "https://music.apple.com/br/song/faixa/\($0)" }.joined(separator: "\n\n")
        let item = BoardItem(kind: .text, title: "", text: text)
        let fake = FakeMusic(arguments: [])
        fake.lookupDelay = .milliseconds(120)
        _ = await NoteMarkdownCards.completedMusic(
            in: item, using: fake, limit: .seconds(2), totalLimit: .milliseconds(200))
        #expect(fake.lookupCalls.count >= 1)
        #expect(fake.lookupCalls.count < 5)
    }
}
