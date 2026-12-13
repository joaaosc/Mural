import Foundation
import Testing

@testable import MuralKit

@Suite("NoteMarkdownExport")
struct NoteMarkdownExportTests {
    private let cardID = UUID(uuidString: "5B0F4C2E-8C0B-4B1F-9D75-3E1A7F2A9C01")!
    private let photo = "7C1D5E3F-9D1C-4C2A-8E86-4F2B8A3BAD02.png"

    private func card(_ title: String = "Faixa") -> EmbeddedCard {
        .music(MusicSnapshot(kind: .song, catalogID: "1", title: title, subtitle: "Artista"))
    }

    private func note(_ text: String, title: String = "", cards: [EmbeddedCard] = []) -> BoardItem {
        BoardItem(
            kind: .text, title: title, text: text,
            attachments: cards.map {
                NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: cardID), pixelWidth: 0, pixelHeight: 0, card: $0)
            })
    }

    private func export(
        _ item: BoardItem, line: (EmbeddedCard, String) -> String? = { _, title in "> **Música** · \(title)" },
        path: (String) -> String? = { "imagens/\($0)" }
    ) -> String {
        NoteMarkdownExport.markdown(for: item, cardLine: line, imagePath: path)
    }

    private var cardLine: String { NoteImageMarkup.cardLine(id: cardID, title: "Faixa") }

    // MARK: Texto fora das linhas internas

    @Test("texto sem linha interna sai byte a byte igual")
    func plainTextIsIdentical() {
        let text =
            "# Título\n\nParágrafo com  dois espaços  \ne **negrito** `código`.\n\n- a\n  - b\n1. x\n\n> citação\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n---\n\n==marca== e <b>html</b> &amp;\n"
        #expect(export(note(text)) == text)
    }

    @Test("texto sem quebra no fim ganha uma")
    func endsWithNewline() {
        #expect(export(note("Olá")) == "Olá\n")
        #expect(export(note("Olá\n\n\n")) == "Olá\n\n\n")
    }

    @Test("CRLF fica como está e o bloco do cartão respeita a linha em branco")
    func crlf() {
        let text = "a\r\n\r\n\(cardLine)\r\n\r\nb\r\n"
        #expect(export(note(text, cards: [card()])) == "a\r\n\r\n> **Música** · Faixa\r\n\r\nb\r\n")
    }

    @Test("bloco de código não muda, mesmo com linhas internas dentro")
    func codeBlockIntact() {
        let text = "```\n\(cardLine)\n![x](\(photo) \"50%\")\n\(NoteImageMarkup.pendingLine(token: cardID))\n```\n"
        #expect(export(note(text, cards: [card()])) == text)
        let indented = "    \(cardLine)\n"
        #expect(export(note(indented, cards: [card()])) == indented)
    }

    // MARK: Cartões embutidos

    @Test("cartão embutido vira uma linha, com linha em branco em volta")
    func cardBecomesBlock() {
        let item = note("antes\n\(cardLine)\ndepois", cards: [card()])
        #expect(export(item) == "antes\n\n> **Música** · Faixa\n\ndepois\n")
    }

    @Test("a linha em branco depois do bloco de citação é garantida")
    func blankLineAfterQuote() {
        let item = note("\(cardLine)\ntexto", cards: [card()])
        #expect(export(item) == "> **Música** · Faixa\n\ntexto\n")
    }

    @Test("cartão com a linha devolvendo nil sai como o título")
    func cardLineNilFallsBackToTitle() {
        let item = note("a\n\n\(cardLine)\n", cards: [card("Faixa *x*")])
        #expect(export(item, line: { _, _ in nil }) == "a\n\nFaixa \\*x\\*\n")
    }

    @Test("o título é o do cartão, não o da linha que perdeu o colchete")
    func titleComesFromCard() {
        let item = note(NoteImageMarkup.cardLine(id: cardID, title: "A]B"), cards: [card("A]B")])
        #expect(export(item, line: { _, title in title }) == "A]B\n")
    }

    @Test("cartão dentro de item de lista e de citação vira o título")
    func cardInsideListAndQuote() {
        let item = note("- \(cardLine)\n\n> veja \(cardLine) hoje\n", cards: [card("Faixa _1_")])
        #expect(export(item) == "- Faixa \\_1\\_\n\n> veja Faixa \\_1\\_ hoje\n")
    }

    @Test("cartão dentro de tabela vira o título")
    func cardInsideTable() {
        let item = note("| a | b |\n|---|---|\n| \(cardLine) | 2 |\n", cards: [card("A|B")])
        #expect(export(item) == "| a | b |\n|---|---|\n| A\\|B | 2 |\n")
    }

    @Test("cartão que não existe mais vira o título como parágrafo, com o marcador escapado")
    func missingCard() {
        let heading = NoteImageMarkup.cardLine(id: cardID, title: "# Plano")
        #expect(export(note("a\n\n\(heading)\n\nb")) == "a\n\n\\# Plano\n\nb\n")
        for (title, expected) in [("> x", "\\> x"), ("- x", "\\- x"), ("1. x", "1\\. x"), ("+ x", "\\+ x")] {
            let line = NoteImageMarkup.cardLine(id: cardID, title: title)
            #expect(export(note(line)) == expected + "\n")
        }
    }

    @Test("campo livre: colchete, asterisco, sublinhado, quebra de linha, & e *NSYNC")
    func freeFieldsAreEscaped() {
        #expect(NoteMarkdownExport.escaped("A [b] *c* _d_\n e") == "A \\[b\\] \\*c\\* \\_d\\_ e")
        #expect(NoteMarkdownExport.escaped("AT&T") == "AT\\&T")
        #expect(NoteMarkdownExport.escaped("*NSYNC") == "\\*NSYNC")
        #expect(NoteMarkdownExport.escaped("a`b\\c<d~e|f") == "a\\`b\\\\c\\<d\\~e\\|f")
        #expect(NoteMarkdownExport.escaped("  muito   espaço \n") == "muito espaço")
        let item = note(cardLine, cards: [card("*NSYNC & AT&T")])
        #expect(export(item, line: { _, _ in nil }) == "\\*NSYNC \\& AT\\&T\n")
    }

    // MARK: Imagens

    @Test("imagem da nota perde o NN% e aponta para imagens/")
    func attachmentImage() {
        let item = note("a\n\n![Foto](\(photo) \"50%\")\n\nb")
        #expect(export(item) == "a\n\n![Foto](imagens/\(photo))\n\nb\n")
    }

    @Test("imagem sem arquivo fica só com o texto alternativo")
    func attachmentImageWithoutFile() {
        let item = note("a\n\n![Foto](\(photo))\n\nb")
        #expect(export(item, path: { _ in nil }) == "a\n\nFoto\n\nb\n")
    }

    @Test("imagem de fora fica como está")
    func externalImageIntact() {
        let text = "![x](https://example.com/a.png \"50%\")\n\n![y](pasta/b.png)\n"
        #expect(export(note(text)) == text)
    }

    @Test("a linha provisória mural-colando sai sem deixar linha em branco a mais")
    func pendingLineRemoved() {
        let pending = NoteImageMarkup.pendingLine(token: cardID)
        #expect(export(note("a\n\n\(pending)\n\nb")) == "a\n\nb\n")
    }

    // MARK: Apple Music por endereço

    @Test("parágrafo que é só um endereço do Apple Music: nil deixa como está, linha troca")
    func appleMusicParagraph() {
        let url = "https://music.apple.com/br/album/a-night-at-the-opera/1440650428"
        let text = "Ouça:\n\n\(url)\n\nfim\n"
        #expect(export(note(text), line: { _, _ in nil }) == text)
        #expect(export(note(text), line: { _, _ in "> **Álbum**" }) == "Ouça:\n\n> **Álbum**\n\nfim\n")
        let withText = "Ouça \(url) hoje\n"
        #expect(export(note(withText), line: { _, _ in "> x" }) == withText)
    }

    // MARK: Título, lista e post-it

    @Test("# título só entra quando a primeira linha do corpo ainda não é ele")
    func titleHeading() {
        #expect(export(note("texto", title: "Ideias")) == "# Ideias\n\ntexto\n")
        #expect(export(note("# Ideias\n\ntexto", title: "Ideias")) == "# Ideias\n\ntexto\n")
        #expect(export(note("Ideias do dia", title: "Ideias")) == "# Ideias\n\nIdeias do dia\n")
        #expect(export(note("Plano\n\ntexto", title: "Plano")) == "Plano\n\ntexto\n")
        #expect(export(note("\n\n  ## Plano \n\ntexto", title: " Plano ")) == "\n\n  ## Plano \n\ntexto\n")
        #expect(export(note("Planos de viagem", title: "Plano")) == "# Plano\n\nPlanos de viagem\n")
        // A sequência de fechamento do título (`# Plano ##`) não impede de reconhecê-lo.
        #expect(export(note("# Plano ##\n\ntexto", title: "Plano")) == "# Plano ##\n\ntexto\n")
        #expect(export(note("# Outro\n\ntexto", title: "Ideias")) == "# Ideias\n\n# Outro\n\ntexto\n")
        #expect(export(note("texto", title: "A [b] *c*")) == "# A \\[b\\] \\*c\\*\n\ntexto\n")
        #expect(export(note("", title: "Só título")) == "# Só título\n")
    }

    @Test("lista com seção depois de tarefas")
    func checklist() {
        let document = ChecklistDocument(
            title: "Mercado", intro: "Para *sábado*",
            sections: [
                ChecklistSection(title: "", entries: [ChecklistEntry(text: "Pão", isDone: true), ChecklistEntry(text: "Leite & ovos")]),
                ChecklistSection(title: "Frutas", entries: [ChecklistEntry(text: "Uva")]),
            ])
        let item = BoardItem(kind: .checklist, title: "Mercado", checklist: document)
        #expect(
            export(item)
                == "# Mercado\n\nPara *sábado*\n\n- [x] Pão\n- [ ] Leite \\& ovos\n\n## Frutas\n\n- [ ] Uva\n")
    }

    @Test("post-it sai com o texto como está")
    func sticky() {
        #expect(export(BoardItem(kind: .sticky, title: "T", text: "Comprar **pão**")) == "Comprar **pão**\n")
    }

    @Test("cartões que não são texto não geram nada")
    func otherKinds() {
        #expect(export(BoardItem(kind: .folder, title: "Pasta")) == "")
        #expect(export(note("", title: "")) == "")
    }

    @Test("músicas da nota: as dos cartões e as dos parágrafos com só um endereço, sem repetição")
    func musicSnapshots() {
        let music = MusicSnapshot(kind: .song, catalogID: "1", title: "Faixa")
        let address = "https://music.apple.com/br/album/a/1440650428"
        let item = note("\(cardLine)\n\n\(address)\n\n\(address)\n\nOuça \(address) hoje\n", cards: [.music(music)])
        let found = NoteMarkdownExport.musicSnapshots(in: item)
        #expect(found.count == 2)
        #expect(found.first == music)
        #expect(found.last?.catalogID == "1440650428")
        #expect(NoteMarkdownExport.musicSnapshots(in: BoardItem(kind: .folder, title: "P")).isEmpty)
    }

    // MARK: Título derivado do texto

    private func derived(_ body: String) -> BoardItem {
        BoardItem(kind: .text, title: ContentClassifier.title(forText: body), text: body)
    }

    @Test("título derivado do texto não vira # na exportação")
    func derivedTitleIsNotRepeated() {
        let long = String(repeating: "palavra ", count: 10) + "fim"
        let bodies = [
            long,
            "**Importante** reunião",
            "- item um\n- item dois",
            "\n\n  Depois da linha em branco",
            "\(cardLine)\n\nTexto depois do cartão",
            "![Foto](\(photo))\n\nTexto depois da imagem",
            "![Foto](\(photo))",
        ]
        for body in bodies {
            let item = derived(body)
            #expect(NoteMarkdownExport.hasDerivedTitle(item), "\(body)")
            #expect(!export(item).hasPrefix("# "), "\(body)")
        }
        #expect(!NoteMarkdownExport.hasDerivedTitle(note("texto", title: "Ideias")))
    }

    @Test("nota só com imagem mantém título automático reconhecido em qualquer idioma e respeita título explícito")
    @MainActor
    func imageOnlyDerivedTitleSurvivesLanguageChangeAndRespectsExplicitTitle() throws {
        let imageBody = "![Foto](\(photo))"
        for automaticTitle in ["Nota", "Note", "Notiz"] {
            let saved = BoardItem(kind: .text, title: automaticTitle, text: imageBody)
            #expect(NoteMarkdownExport.hasDerivedTitle(saved), "\(automaticTitle)")
            #expect(!export(saved).hasPrefix("# "), "\(automaticTitle)")
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralExplicitNoteTitle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = BoardItem(kind: .text, title: "Nota", text: imageBody)
        let model = BoardModel(board: Board(items: [initial]), store: BoardStore(directory: directory), persistence: .deferred)

        #expect(model.renameItem(initial.id, to: "Note"))
        let renamed = try #require(model.item(id: initial.id))
        #expect(renamed.titleSetByUser)
        #expect(!NoteMarkdownExport.hasDerivedTitle(renamed))
        #expect(export(renamed).hasPrefix("# Note\n"))

        model.updateNote(initial.id, title: "", text: imageBody)
        let cleared = try #require(model.item(id: initial.id))
        #expect(!cleared.titleSetByUser)
        #expect(NoteMarkdownExport.hasDerivedTitle(cleared))
        #expect(!export(cleared).hasPrefix("# "))
    }

    // MARK: Referências internas em lista e citação

    @Test("anexo dentro de citação e de item de lista ganha o caminho de imagens/ e perde o NN%")
    func attachmentInsideQuoteAndList() {
        let line = "![Foto](\(photo) \"50%\")"
        let item = note("> veja \(line)\n\n- \(line)\n")
        #expect(export(item) == "> veja ![Foto](imagens/\(photo))\n\n- ![Foto](imagens/\(photo))\n")
        #expect(export(item, path: { _ in nil }) == "> veja Foto\n\n- Foto\n")
    }

    @Test("marcador provisório dentro de citação e de item de lista sai")
    func pendingInsideQuoteAndList() {
        let pending = NoteImageMarkup.pendingLine(token: cardID)
        let item = note("> a \(pending)\n\n- \(pending)\n")
        let result = export(item)
        #expect(!result.contains("mural-colando"))
        #expect(result.hasPrefix("> a "))
    }

    @Test("cartão e foto em linha são convertidos sem quebrar a estrutura nem o texto vizinho")
    func inlineReferences() {
        let image = "![A|B](<\(photo)> \"30%\")"
        let body =
            "# Ouça \(cardLine)\n\nA \(image) e \(cardLine) aqui.\n\n- \(cardLine)\n\n> \(cardLine)\n\n| A | B |\n|---|---|\n| \(cardLine) | 2 |"
        let item = note(body, cards: [card("Música [1]")])
        var images: [String] = []
        let result = NoteMarkdownExport.markdown(
            for: item,
            cardLine: { _, _ in
                Issue.record("Cartão em linha virou bloco")
                return nil
            },
            imagePath: {
                images.append($0)
                return "imagens/\($0)"
            },
            inlineCardText: { _, title in "**\(NoteMarkdownExport.escaped(title))** · Artista" })
        let expected = body.replacingOccurrences(of: cardLine, with: "**Música \\[1\\]** · Artista")
            .replacingOccurrences(of: image, with: "![A\\|B](imagens/\(photo))")
        #expect(result == expected + "\n")
        #expect(images == [photo])
        #expect(!NoteMarkdownExport.hasUnresolvedAttachments(in: item))
        #expect(NoteMarkdownExport.musicSnapshots(in: item).map(\.title) == ["Música [1]"])
    }

    @Test("cartões ausentes e colagens provisórias são detectados em linha e em bloco")
    func unresolvedReferences() {
        let pending = NoteImageMarkup.pendingLine(token: cardID)
        for body in [cardLine, pending, "Antes \(pending)", "- \(cardLine)", "# \(pending)", "![x](mural-card:inválido)"] {
            #expect(NoteMarkdownExport.hasUnresolvedAttachments(in: note(body)), "\(body)")
        }
        let extra = note("\(cardLine)\n\n\(pending)", cards: [card()])
        #expect(NoteMarkdownExport.hasUnresolvedAttachments(in: extra))
        #expect(!NoteMarkdownExport.hasUnresolvedAttachments(in: note("![Foto](\(photo))")))
        #expect(!NoteMarkdownExport.hasUnresolvedAttachments(in: note("![x](https://example.com/a.png)")))
    }

    @Test("exemplos de sintaxe em código e escapes são preservados sem resolver anexos")
    func literalReferences() {
        let pending = NoteImageMarkup.pendingLine(token: cardID)
        for literal in [
            "`\(cardLine)` e ``\(pending)``", "- `\(pending)`", "> ```\n> \(pending)\n> ```",
            "~~~\n\(pending)\n\(cardLine)\n~~~", "    \(pending)", "\\\(cardLine)", "- \\![a](\(photo))",
        ] {
            let item = note(literal)
            #expect(!NoteMarkdownExport.hasUnresolvedAttachments(in: item), "\(literal)")
            #expect(export(item) == literal + "\n", "\(literal)")
            #expect(NoteMarkdownExport.musicSnapshots(in: note(literal, cards: [card()])).isEmpty)
        }
        let mixed = note("`\(cardLine)` e também \(cardLine).", cards: [card()])
        #expect(export(mixed) == "`\(cardLine)` e também Faixa.\n")
    }

    @Test("texto alternativo e título real sobrevivem com imagens e sem elas")
    func imageCaptionAndDestination() {
        let image = "![# *Foto* & Cia](\(photo) \"Pôr do sol\")"
        let item = note(image)
        #expect(
            export(item, path: { "imágenes #1 (100%)?/\($0)" })
                == "![# \\*Foto\\* \\& Cia](imágenes%20%231%20%28100%25%29%3F/\(photo) \"Pôr do sol\")\n")
        #expect(export(item, path: { _ in nil }) == "\\# \\*Foto\\* \\& Cia — Pôr do sol\n")
        #expect(export(note("![](\(photo))"), path: { _ in nil }) == NoteImageMarkup.defaultAlt + "\n")
    }

    @Test("cartão de música e endereço avulso idêntico podem ter representações distintas")
    func musicAndURLAreIndependent() throws {
        let address = try #require(URL(string: "https://music.apple.com/br/album/disco/1?i=2"))
        let song = try #require(AppleMusicLink.snapshot(from: address))
        let item = note("\(cardLine)\n\n\(address.absoluteString)", cards: [.music(song)])
        #expect(NoteMarkdownExport.musicSnapshots(in: item) == [song])
        let result = NoteMarkdownExport.markdown(
            for: item, cardLine: { _, _ in "> Faixa" }, imagePath: { _ in nil }, musicLine: { _ in nil })
        #expect(result == "> Faixa\n\n\(address.absoluteString)\n")
    }

    @Test("legenda e etiquetas escapadas entram uma vez em cada tipo de texto")
    func labelsAndCaption() {
        let tags = ["A|B", "x&y"]
        let caption = "Ler *agora*"
        let content = "**Etiquetas** · A\\|B · x\\&y\n\n**Legenda** · Ler \\*agora\\*\n\n"
        let note = BoardItem(kind: .text, title: "Título #", text: "Corpo", caption: caption, tags: tags)
        let sticky = BoardItem(kind: .sticky, title: "", text: "Corpo", caption: caption, tags: tags)
        let document = ChecklistDocument(title: "Lista", intro: "Corpo", sections: [])
        let list = BoardItem(kind: .checklist, title: "Lista", caption: caption, checklist: document, tags: tags)
        #expect(export(note) == "# Título \\#\n\n" + content + "Corpo\n")
        #expect(export(sticky) == content + "Corpo\n")
        #expect(export(list) == "# Lista\n\n" + content + "Corpo\n")
    }

    @Test("imagem de fora dentro de citação fica como está")
    func externalImageInsideQuote() {
        let text = "> ![x](https://example.com/a.png \"50%\")\n"
        #expect(export(note(text)) == text)
    }

    // MARK: Linha provisória e cartões vizinhos

    @Test("linha provisória colada a um parágrafo não junta dois parágrafos")
    func pendingGluedKeepsParagraphs() {
        let pending = NoteImageMarkup.pendingLine(token: cardID)
        #expect(export(note("a\n\(pending)\n\nb")) == "a\n\nb\n")
        #expect(export(note("a\n\(pending)\nb")) == "a  \nb\n")
        #expect(export(note("a\n\n\(pending)\nb")) == "a\n\nb\n")
    }

    @Test("dois cartões seguidos e nota que começa com cartão")
    func adjacentCards() {
        let second = UUID(uuidString: "7C1D5E3F-9D1C-4C2A-8E86-4F2B8A3BAD02")!
        let attachments = [
            NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: cardID), pixelWidth: 0, pixelHeight: 0, card: card("Um")),
            NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: second), pixelWidth: 0, pixelHeight: 0, card: card("Dois")),
        ]
        let text = "\(NoteImageMarkup.cardLine(id: cardID, title: "Um"))\n\(NoteImageMarkup.cardLine(id: second, title: "Dois"))\nfim"
        let item = BoardItem(kind: .text, title: "", text: text, attachments: attachments)
        #expect(export(item) == "> **Música** · Um\n\n> **Música** · Dois\n\nfim\n")
    }

    // MARK: Quebras de linha explícitas

    @Test("parágrafo: cada linha, menos a última do bloco, ganha dois espaços")
    func paragraphHardBreaks() {
        #expect(export(note("a\nb\nc")) == "a  \nb  \nc\n")
        #expect(export(note("a\nb\n\nc\nd\n")) == "a  \nb\n\nc  \nd\n")
    }

    @Test("item de lista com linha de continuação e citação de várias linhas")
    func listItemAndQuoteHardBreaks() {
        #expect(export(note("- a\n  b\n- c\n")) == "- a  \n  b\n- c\n")
        #expect(export(note("> a\n> b\n")) == "> a  \n> b\n")
        #expect(export(note("> a\n>\n> b\n")) == "> a  \n>\n> b\n")
    }

    @Test("código, tabela, título e linha de cartão não mudam")
    func hardBreaksLeaveBlocksIntact() {
        let fenced =
            "```\na\nb\n```\n\n    c\n    d\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n# t\n\n> ```\n> a\n> b\n> ```\n"
        #expect(export(note(fenced)) == fenced)
        #expect(export(note("a\n\(cardLine)\nb", cards: [card()])) == "a\n\n> **Música** · Faixa\n\nb\n")
    }

    @Test("post-it e abertura de lista de tarefas também mantêm as quebras de linha")
    func hardBreaksInStickyAndChecklistIntro() {
        #expect(export(BoardItem(kind: .sticky, title: "T", text: "a\nb")) == "a  \nb\n")
        let document = ChecklistDocument(
            title: "Mercado", intro: "linha 1\nlinha 2",
            sections: [ChecklistSection(title: "", entries: [ChecklistEntry(text: "Pão")])])
        let item = BoardItem(kind: .checklist, title: "Mercado", checklist: document)
        #expect(export(item) == "# Mercado\n\nlinha 1  \nlinha 2\n\n- [ ] Pão\n")
    }

    @Test("item de lista com cerca ou código recuado não ganha dois espaços dentro do código")
    func hardBreaksSkipListItemsHoldingCode() {
        let fenced = "- a\n  - b\n    ```\n    x\n    y\n    ```\n"
        #expect(export(note(fenced)) == fenced)
        let indented = "- a\n\n    code1\n    code2\n"
        #expect(export(note(indented)) == indented)
        #expect(export(note("- a\n  b\n  c\n")) == "- a  \n  b  \n  c\n")
    }

    @Test("linha que já termina em dois espaços ou em barra invertida fica como está")
    func hardBreaksSkipExplicitBreaks() {
        #expect(export(note("a  \nb\nc")) == "a  \nb  \nc\n")
        #expect(export(note("a\\\nb")) == "a\\\nb\n")
        #expect(export(note("a\\\\\nb")) == "a\\\\  \nb\n")
        #expect(export(note("a \nb")) == "a   \nb\n")
    }

    @Test("CRLF e CR: os dois espaços vão antes da quebra, que não muda")
    func hardBreaksKeepLineEndings() {
        #expect(export(note("a\r\nb\r\n")) == "a  \r\nb\r\n")
        #expect(export(note("a\rb")) == "a  \rb\n")
    }

    @Test("texto e imagem em linhas coladas ganham a quebra; com linha em branco no meio, não")
    func hardBreaksAroundImage() {
        let image = "![Foto](\(photo) \"50%\")"
        #expect(export(note("texto\n\(image)\nmais")) == "texto  \n![Foto](imagens/\(photo))  \nmais\n")
        #expect(export(note("texto\n\n\(image)\n\nmais")) == "texto\n\n![Foto](imagens/\(photo))\n\nmais\n")
    }

    @Test("reaberto como Markdown, o texto mantém a quebra entre as linhas")
    func hardBreaksSurviveReopening() throws {
        let markdown = export(note("linha1\nlinha2"))
        let reopened = try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full))
        #expect(String(reopened.characters).split(whereSeparator: \.isNewline).map(String.init) == ["linha1", "linha2"])
    }

    // MARK: Continuação preguiçosa (citação e tabela seguidas de linha colada)

    /// Os blocos que envolvem o trecho `text` quando `markdown` é reaberto pelo padrão (CommonMark com tabelas), do mais interno ao mais
    /// externo; vazio se o trecho não existe.
    private func blocks(around text: String, in markdown: String) throws -> [String] {
        let reopened = try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full))
        let run = reopened.runs.first { String(reopened[$0.range].characters) == text }
        return run?.presentationIntent?.components.map { String(describing: $0.kind) } ?? []
    }

    @Test("linha colada depois da citação sai em parágrafo próprio, fora da citação")
    func lineAfterQuoteStaysOutside() throws {
        // Controle: sem a linha em branco o padrão junta "b" à citação.
        #expect(try blocks(around: "b", in: "> a\nb\n") == ["paragraph", "blockQuote"])
        let markdown = export(note("> a\nb"))
        #expect(markdown == "> a\n\nb\n")
        #expect(try blocks(around: "b", in: markdown) == ["paragraph"])
        #expect(export(note("> a\n> b\nc\nd")) == "> a  \n> b\n\nc  \nd\n")
        #expect(export(note("> a\r\nb\r\n")) == "> a\r\n\r\nb\r\n")
    }

    @Test("imagem, código recuado e linha de tabela coladas à citação também saem dela")
    func otherBlocksAfterQuoteStayOutside() throws {
        let image = "![Foto](\(photo) \"50%\")"
        #expect(export(note("> a\n\(image)")) == "> a\n\n![Foto](imagens/\(photo))\n")
        #expect(export(note("> a\n    b")) == "> a\n\n    b\n")
        #expect(export(note("> a\n| x | y |\n|---|---|\n| 1 | 2 |")) == "> a\n\n| x | y |\n|---|---|\n| 1 | 2 |\n")
    }

    @Test("linha colada depois da tabela sai em parágrafo próprio, fora da tabela")
    func lineAfterTableStaysOutside() throws {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |"
        // Controle: sem a linha em branco o padrão faz de "texto" uma linha da tabela.
        let glued = try blocks(around: "texto", in: table + "\ntexto\n")
        #expect(glued.contains { $0.hasPrefix("tableRow") })
        let markdown = export(note(table + "\ntexto"))
        #expect(markdown == table + "\n\ntexto\n")
        #expect(try blocks(around: "texto", in: markdown) == ["paragraph"])
        #expect(export(note(table + "\n![Foto](\(photo) \"50%\")")) == table + "\n\n![Foto](imagens/\(photo))\n")
        let crlf = table.replacingOccurrences(of: "\n", with: "\r\n")
        #expect(export(note(crlf + "\r\ntexto")) == crlf + "\r\n\r\ntexto\n")
    }

    @Test("citação e tabela que já têm linha em branco, ou que o padrão já separa, saem como estão")
    func quoteAndTableAlreadySeparatedAreIntact() {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |"
        for text in [
            "> a\n\nb\n", "> a\n\n\nb\n", "> a\n- b\n", "> a\n# t\n", "> a\n---\n", "> a\n```\nc\n```\n",
            table + "\n\nb\n", table + "\n- b\n", table + "\n# t\n", table + "\n> q\n", "> a\n", table + "\n",
        ] {
            #expect(export(note(text)) == text, "\(text.debugDescription)")
        }
    }

    @Test("item numerado que não começa em 1 depois da citação ou da tabela o padrão já mantém fora delas")
    func numberedItemAfterQuoteOrTableNeedsNoSeparator() throws {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |"
        for (text, number) in [("> a\n2. x", 2), ("> a\n10. x", 10), (table + "\n2. x", 2), (table + "\n10. x", 10)] {
            // A regra do CommonMark diria que "2." não interrompe o parágrafo, mas o interpretador do sistema abre lista própria
            // fora da citação e da tabela: não há o que separar e os bytes ficam como estão.
            let markdown = export(note(text))
            #expect(markdown == text + "\n", "\(text.debugDescription)")
            #expect(
                try blocks(around: "x", in: markdown) == ["paragraph", "listItem \(number)", "orderedList"],
                "\(text.debugDescription)")
        }
    }

    @Test("título setext colado à citação ou à tabela sai como título, fora delas")
    func setextHeadingAfterQuoteOrTableStaysOutside() throws {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |"
        // Controles: sem a linha em branco o padrão faz do texto uma linha da citação ou da tabela.
        #expect(try blocks(around: "texto", in: "> a\ntexto\n---\n") == ["paragraph", "blockQuote"])
        #expect(try blocks(around: "texto", in: table + "\ntexto\n---\n").contains { $0.hasPrefix("tableRow") })
        #expect(export(note("> a\ntexto\n---")) == "> a\n\ntexto\n---\n")
        #expect(export(note("> a\ntexto\n===")) == "> a\n\ntexto\n===\n")
        #expect(export(note(table + "\ntexto\n---")) == table + "\n\ntexto\n---\n")
        #expect(export(note("> a\r\ntexto\r\n---\r\n")) == "> a\r\n\r\ntexto\r\n---\r\n")
        for text in ["> a\ntexto\n---", "> a\ntexto\n===", table + "\ntexto\n---"] {
            let kinds = try blocks(around: "texto", in: export(note(text)))
            #expect(kinds.count == 1 && kinds[0].hasPrefix("header"), "\(text.debugDescription)")
        }
    }

    @Test("tabela colada à outra tabela, de cabeçalho sem barra, sai em bloco próprio")
    func tableAfterTableStaysOutside() throws {
        let table = "| a | b |\n|---|---|\n| 1 | 2 |"
        // Controle: sem a linha em branco o padrão faz do cabeçalho da segunda uma linha da primeira.
        let second = "hdr\n---|\nc |"
        #expect(try blocks(around: "hdr", in: table + "\n" + second + "\n").contains { $0.hasPrefix("tableRow") })
        let markdown = export(note(table + "\n" + second))
        #expect(markdown == table + "\n\n" + second + "\n")
        #expect(try blocks(around: "hdr", in: markdown).contains("tableHeaderRow"))
        // Cabeçalho de uma célula e delimitador de duas: o padrão não o lê como tabela, mas também não o puxa para a primeira.
        let odd = export(note(table + "\nhdr\n---|---\nc | d"))
        #expect(odd == table + "\n\nhdr\n---|---\nc | d\n")
        #expect(try blocks(around: "hdr", in: odd) == ["paragraph"])
        // Cabeçalho com `|`: o Mural já o lê como linha da primeira tabela (um bloco só), como o padrão; nada a separar.
        let same = table + "\nh1 | h2\n---|---\nc | d"
        #expect(export(note(same)) == same + "\n")
    }

    @Test("lista de três níveis: a exportação põe dois espaços nas linhas internas e o padrão lê a mesma lista")
    func threeLevelListKeepsReading() throws {
        let text = "- a\n  - b\n    - c\n      - d"
        let markdown = export(note(text))
        // O segmentador chama "    - c" de continuação de "  - b" (4 colunas não abrem item): a quebra explícita vale nas duas linhas
        // internas do bloco. O interpretador lê a lista igual com ou sem esses espaços; os bytes ficam fixos aqui de propósito.
        #expect(markdown == "- a\n  - b  \n    - c  \n      - d\n")
        for letter in ["a", "b", "c", "d"] {
            #expect(try blocks(around: letter, in: markdown) == blocks(around: letter, in: text + "\n"), "\(letter)")
        }
        #expect(try blocks(around: "d", in: markdown).filter { $0.hasPrefix("listItem") }.count == 4)
    }

    // MARK: Item numerado com continuação recuada

    @Test("item numerado de dois dígitos com continuação alinhada ao texto mantém a quebra")
    func longNumberedItemKeepsBreak() throws {
        let markdown = export(note("10. a\n    b\n11. c\n"))
        #expect(markdown == "10. a  \n    b\n11. c\n")
        // Controle: sem os dois espaços o padrão junta "a" e "b" num espaço só.
        let soft = try AttributedString(markdown: "10. a\n    b\n", options: .init(interpretedSyntax: .full))
        #expect(String(soft.characters) == "a b")
        let reopened = try AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full))
        #expect(String(reopened.characters).split(whereSeparator: \.isNewline).first == "a")
        #expect(String(reopened.characters).contains("a\nb"))
        #expect(export(note("1. a\n    b\n")) == "1. a  \n    b\n")
        #expect(export(note("- a\n    b\n")) == "- a  \n    b\n")
    }

    @Test("item com código dentro continua intacto, mesmo com a continuação mais funda")
    func itemHoldingCodeStaysIntactWithDeepIndent() {
        for text in [
            "10. a\n\n        code1\n        code2\n", "- a\n\n      code1\n      code2\n", "-     code\n    more\n",
            "10. a\n    ```\n    x\n    y\n    ```\n",
        ] {
            #expect(export(note(text)) == text)
        }
    }

    @Test("NOTAS.md e README.md saem literais, sem escape")
    func markdownFileNamesStayLiteral() {
        // O arquivo fica fiel à nota: ".md" é domínio da Moldávia e alguns editores o destacam como link, mas isso é escolha do leitor.
        let text = "Veja o NOTAS.md e o README.md na raiz.\n\n- NOTAS.md\n- [ ] README.md\n"
        #expect(export(note(text)) == text)
    }

    @Test("endereço de link escapa espaço, parênteses e sinais de menor e maior")
    func linkDestination() {
        let url = URL(string: "https://example.com/a%20b(c)")!
        #expect(NoteMarkdownExport.linkDestination(for: url) == "https://example.com/a%20b%28c%29")
    }
}
