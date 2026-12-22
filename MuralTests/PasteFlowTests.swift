import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

@MainActor
@Suite("Colar e copiar texto")
struct PasteFlowTests {
    /// Área de transferência própria do teste, para não mexer na do usuário.
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("MuralTests-\(UUID().uuidString)"))
    }

    @Test("A prévia não repete o título colado nem remove o início de outra palavra")
    func previewTitle() throws {
        let importer = ItemImporter(itemsDirectory: FileManager.default.temporaryDirectory)
        let body = "Passeio de sábado\r\n- Feira\n- Café"
        let note = try importer.importText(body)
        let preview = PaperCard.previewItem(note)
        #expect(preview.title == "Passeio de sábado")
        #expect(preview.text == "- Feira\n- Café")
        #expect(note.text == body)
        var named = note
        named.titleSetByUser = true
        #expect(named.bodyAfterMatchingTitle == nil)
        #expect(PaperCard.previewItem(named).text == body)
        let short = try importer.importText("Café")
        #expect(PaperCard.previewItem(short).text == nil)
        let prefix = BoardItem(kind: .text, title: "Plano", text: "Planos de viagem")
        #expect(PaperCard.previewItem(prefix).text == prefix.text)
        let long = try importer.importText("Feira\n" + String(repeating: "a", count: 20_000))
        #expect(PaperCard.previewItem(long).title.isEmpty)
        #expect(PaperCard.previewItem(long).text == long.text)
    }

    @Test("Texto solto mantém o conteúdo para a nota")
    func plainText() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("Ligar para o marceneiro", forType: .string)
        guard case .text(let text) = PasteboardImporter.read(from: pasteboard) else {
            Issue.record("Texto solto deveria chegar como .text")
            return
        }
        #expect(text == "Ligar para o marceneiro")
    }

    @Test("Só espaços não criam cartão")
    func blankTextIsNothing() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("  \n ", forType: .string)
        guard case .nothing = PasteboardImporter.read(from: pasteboard) else {
            Issue.record("Texto só com espaços deveria ser .nothing")
            return
        }
    }

    @Test("Imagem continua sendo lida como dados, para virar cartão na hora")
    func imageIsReadAsData() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        guard case .data(_, let fileExtension, let kind, _) = PasteboardImporter.read(from: pasteboard) else {
            Issue.record("Imagem PNG deveria ser lida como dados")
            return
        }
        #expect(fileExtension == "png")
        #expect(kind == .image)
    }

    @Test("A colagem mantém listas e textos longos na nota, sem cortar o corpo")
    func plainPasteKeepsText() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let importer = ItemImporter(itemsDirectory: FileManager.default.temporaryDirectory)
        let folder = UUID()
        for body in ["Compras\n- pão\n- leite", String(repeating: "palavra ", count: 80) + "fim"] {
            pasteboard.clearContents()
            pasteboard.setString(body, forType: .string)
            guard case .text(let text) = PasteboardImporter.read(from: pasteboard) else {
                Issue.record("O texto não chegou à colagem")
                return
            }
            let card = try importer.importText(text, parentID: folder)
            #expect(card.kind == .text && card.parentID == folder)
            #expect(card.text == body)
        }
    }

    @Test("Nota copiada leva o título como `#` e volta igual ao colar")
    func copiedNoteRoundTrips() throws {
        let note = BoardItem(kind: .text, title: "Visita", text: "Corpo da nota. Com duas frases.")
        let markdown = PasteboardExporter.markdown(of: note)
        #expect(markdown == "# Visita\n\nCorpo da nota. Com duas frases.")
        let pasted = try ItemImporter(itemsDirectory: FileManager.default.temporaryDirectory).importText(markdown, as: .text)
        #expect(pasted.title == note.title)
        #expect(pasted.text == note.text)

        // Título que já é a primeira linha do corpo, ou corpo com `#`, não ganha outro título.
        let plain = BoardItem(kind: .text, title: "Comprar tinta", text: "Comprar tinta\nazul e branca")
        #expect(PasteboardExporter.markdown(of: plain) == "Comprar tinta\nazul e branca")
        let heading = BoardItem(kind: .text, title: "Outro", text: "# Já tem\ncorpo")
        #expect(PasteboardExporter.markdown(of: heading) == "# Já tem\ncorpo")
        #expect(PasteboardExporter.markdown(of: BoardItem(kind: .text, title: "Só título")) == "# Só título")
    }
}
