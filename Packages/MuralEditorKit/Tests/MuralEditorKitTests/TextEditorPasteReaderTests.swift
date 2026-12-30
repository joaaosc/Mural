import AppKit
import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

@MainActor
@Suite("Leitor de colagem do editor de texto")
struct TextEditorPasteReaderTests {
    private func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("mural-editor-teste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    private let vCard = "BEGIN:VCARD\nVERSION:3.0\nN:Tal;Fulana;;;\nFN:Fulana Tal\nEND:VCARD\n"

    private func pngData() throws -> Data {
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }

    @Test("Nada na área de transferência")
    func nothing() {
        guard case .nothing = TextEditorPasteReader.read(from: makePasteboard()) else {
            Issue.record("esperava .nothing")
            return
        }
    }

    @Test("vCard vira contatos e vale mais que o texto que vem junto")
    func vCardComesFirst() {
        let pasteboard = makePasteboard()
        pasteboard.setData(Data(vCard.utf8), forType: ContactVCardReader.vCardType)
        pasteboard.setString("Fulana Tal", forType: .string)
        guard case .contacts(let drafts) = TextEditorPasteReader.read(from: pasteboard) else {
            Issue.record("esperava .contacts")
            return
        }
        #expect(drafts.first?.snapshot.displayName == "Fulana Tal")
    }

    @Test("Células do Excel viram tabela em Markdown, mesmo com a imagem delas junto, num bloco separado do texto")
    func spreadsheetCells() throws {
        let pasteboard = makePasteboard()
        pasteboard.setString("Mês\tDias\r\nJaneiro\t31\r\nFevereiro\t28", forType: .string)
        pasteboard.setData(try pngData(), forType: .png)
        let paste = TextEditorPasteReader.read(from: pasteboard)
        guard case .table(let markdown) = paste else {
            Issue.record("esperava .table")
            return
        }
        #expect(markdown.hasPrefix("| Mês       | Dias |\n| --------- | ---: |\n| Janeiro   |   31 |"))
        let document = TextEditorDocument()
        document.insertText("Antes")
        #expect(document.paste(paste))
        #expect(document.text == "Antes\n\n\(markdown)")
    }

    @Test("Link do Apple Music vira música")
    func music() {
        let pasteboard = makePasteboard()
        pasteboard.setString("https://music.apple.com/br/album/abbey-road/1441164426", forType: .string)
        guard case .music(let drafts) = TextEditorPasteReader.read(from: pasteboard) else {
            Issue.record("esperava .music")
            return
        }
        #expect(drafts.count == 1)
    }

    @Test("Texto que é só endereços vira links; um parágrafo com um link continua texto")
    func linksOnlyWhenTheTextIsOnlyAddresses() {
        let only = makePasteboard()
        only.setString("https://example.com/a\nhttps://example.com/b", forType: .string)
        guard case .links(let drafts) = TextEditorPasteReader.read(from: only) else {
            Issue.record("esperava .links")
            return
        }
        #expect(drafts.count == 2)

        let paragraph = makePasteboard()
        paragraph.setString("Veja https://example.com/a para detalhes.", forType: .string)
        guard case .text(let text) = TextEditorPasteReader.read(from: paragraph) else {
            Issue.record("esperava .text")
            return
        }
        #expect(text.hasPrefix("Veja"))
    }

    @Test("Dados de imagem viram imagens e texto simples vira texto")
    func imagesAndText() throws {
        let image = makePasteboard()
        image.setData(try pngData(), forType: .png)
        guard case .images(let pieces) = TextEditorPasteReader.read(from: image), pieces.count == 1 else {
            Issue.record("esperava .images")
            return
        }

        let plain = makePasteboard()
        plain.setString("só texto", forType: .string)
        guard case .text(let text) = TextEditorPasteReader.read(from: plain) else {
            Issue.record("esperava .text")
            return
        }
        #expect(text == "só texto")
    }

    @Test("Células viram tabela, mas num bloco de código entram como texto, e não como a imagem que o Excel copia junto")
    func cellsInsideCodeBlock() throws {
        let cells = makePasteboard()
        cells.setString("a\tb\nc\td", forType: .string)
        cells.setData(try pngData(), forType: .png)
        guard case .table = TextEditorPasteReader.read(from: cells),
            case .text(let text) = TextEditorPasteReader.read(from: cells, inCodeBlock: true)
        else {
            Issue.record("esperava .table fora do bloco e .text dentro dele")
            return
        }
        #expect(text == "a\tb\nc\td")
        let view = NSTextView()
        view.string = "x\n```\ny\n```\nz"
        // Antes da cerca, no fim dela, no código, no começo da cerca que fecha e depois dela.
        let inside = [2, 5, 7, 8, 11, 13].map { place in
            view.setSelectedRange(NSRange(location: place, length: 0))
            return view.pastesIntoCodeBlock
        }
        #expect(inside == [false, true, true, true, false, false])
        view.string = "```\nsem fim"
        view.setSelectedRange(NSRange(location: 11, length: 0))
        #expect(view.pastesIntoCodeBlock)
    }

    @Test("Cada tipo vira o cartão embutido certo, sem foto de contato nem capa de música")
    func mapsToEmbeddedCards() {
        let contact = ContactDraft(
            snapshot: ContactSnapshot(givenName: "Ana", thumbnailFile: "foto.png"), thumbnailData: Data([1]))
        let music = MusicDraft(snapshot: MusicSnapshot(kind: .song, title: "Faixa", subtitle: "Artista", artworkFile: "capa.jpg"))
        let link = LinkDraft(url: URL(string: "https://example.com")!, title: "Exemplo")
        #expect(TextEditorPaste.contacts([contact]).embeddedCards == [.contact(contact.snapshot)])
        #expect(TextEditorPaste.music([music]).embeddedCards == [.music(MusicSnapshot(kind: .song, title: "Faixa"))])
        guard case .link(let info)? = TextEditorPaste.links([link]).embeddedCards.first else {
            Issue.record("esperava .link")
            return
        }
        #expect(info.url == link.url && info.pageTitle == "Exemplo" && info.preview == .pending)
        #expect(TextEditorPaste.text("x").embeddedCards.isEmpty && TextEditorPaste.nothing.embeddedCards.isEmpty)
    }

    @Test("O Editor rejeita o cartão com credenciais e descarta a imagem de prévia com credenciais")
    func rejectsLinkCredentialsInEmbeddedCards() throws {
        let bad = try #require(URL(string: "https://demo:sample@example.com/"))
        let good = try #require(URL(string: "https://example.com/guia?pagina=2#secao"))
        let cards = TextEditorPaste.links([LinkDraft(url: bad), LinkDraft(url: good, imageURL: bad)]).embeddedCards

        #expect(cards == [.link(LinkInfo(url: good))])
    }

    @Test("Parágrafo com um link continua texto mesmo com os tipos de link do Safari na área de transferência")
    func paragraphWinsOverSafariLinkTypes() {
        let pasteboard = makePasteboard()
        pasteboard.setString("Veja https://example.com/a para detalhes.", forType: .string)
        pasteboard.setPropertyList(
            [["https://example.com/a"], ["Exemplo"]], forType: NSPasteboard.PasteboardType("WebURLsWithTitlesPboardType"))
        guard case .text = TextEditorPasteReader.read(from: pasteboard) else {
            Issue.record("esperava .text")
            return
        }
    }
}
