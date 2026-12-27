import AppKit
import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI
import Testing

@testable import Mural

/// A página de leitura da nota: os trechos que a busca abre e fecha.
@MainActor
@Suite("Página de leitura da nota")
struct NoteReadingPageTests {
    static let source = """
        A primeira frase do primeiro bloco. A segunda frase do primeiro bloco.

        A primeira frase do segundo bloco. A segunda frase do segundo bloco.

        A primeira frase do terceiro bloco. A segunda frase do terceiro bloco.
        """

    private static let ids = NoteFolding.fold(source, record: nil).document.stretchIDs

    @Test("O texto começa inteiro e cada parágrafo dobra de forma independente")
    func defaultIsExpanded() throws {
        let ids = Self.ids
        try #require(ids.count == 3)
        var folds = ParagraphFolds()
        #expect(folds.hidden.isEmpty)
        folds.toggle(ids[1])
        #expect(folds.hidden == [ids[1]])
        folds.toggle(ids[1])
        #expect(folds.closed.isEmpty)
    }

    @Test("A busca abre os parágrafos que atinge e os fecha quando deixa de atingi-los")
    func opensAndClosesWhatTheSearchReaches() {
        let ids = Self.ids
        var folds = ParagraphFolds(closed: Set(ids))
        folds.search([ids[1]])
        #expect(folds.hidden == [ids[0], ids[2]])
        #expect(folds.searchOpened == [ids[1]])
        folds.search([ids[2]])
        #expect(folds.hidden == [ids[0], ids[1]])
        #expect(folds.searchOpened == [ids[2]])
        #expect(folds.closed == Set(ids))
        folds.search([])
        #expect(folds.hidden == Set(ids))
        #expect(folds.searchOpened.isEmpty)
    }

    @Test("O que a pessoa abriu continua dela: a busca não o fecha depois")
    func personOpenedStretchesStay() {
        let ids = Self.ids
        var folds = ParagraphFolds(closed: Set(ids))
        folds.toggle(ids[0])
        folds.search([ids[0], ids[1]])
        #expect(folds.hidden == [ids[2]])
        #expect(folds.searchOpened == [ids[1]])
        folds.search([])
        #expect(folds.hidden == [ids[1], ids[2]])
    }

    @Test("Durante a busca é possível recolher um achado ou reabri-lo de forma permanente")
    func personClosingDuringSearch() {
        let id = Self.ids[1]
        var folds = ParagraphFolds(closed: [id])
        folds.search([id])
        folds.toggle(id)
        #expect(folds.hidden == [id])
        folds.search([])
        #expect(folds.hidden == [id])
        #expect(folds.searchOpened.isEmpty)
        folds.search([id])
        folds.toggle(id)
        folds.toggle(id)
        folds.search([])
        #expect(folds.hidden.isEmpty)
    }

    @Test("Trecho que não existe mais no documento é ignorado, sem derrubar nem ficar na conta")
    func unknownIDsAreIgnored() throws {
        var folds = ParagraphFolds(closed: Set(Self.ids))
        let missing = try #require(StretchID(path: [42]))
        folds.search([missing])
        #expect(folds.hidden == Set(Self.ids))
        #expect(folds.searchOpened.isEmpty)
    }

    @Test("A transição Metal só altera a opacidade e termina sem resíduo")
    func paragraphFade() throws {
        func pixel(_ progress: Float, y: CGFloat) throws -> RenderedPixel {
            try RenderedPixel.read(
                Color.white.colorEffect(ShaderLibrary.default.muralParagraphFade(.boundingRect, .float(progress))),
                size: CGSize(width: 80, height: 80), at: CGPoint(x: 40, y: y))
        }
        #expect(try pixel(0, y: 4).alpha == 0)
        let top = try pixel(0.5, y: 4)
        let bottom = try pixel(0.5, y: 76)
        #expect(top.isNeutral && bottom.isNeutral)
        #expect(top.alpha > bottom.alpha && top.alpha < 0.6 && bottom.alpha > 0.4)
        #expect(try pixel(1, y: 76).alpha == 1)
    }

    @Test("Recolher reduz a altura do texto e preserva os outros blocos nos dois temas")
    func paragraphAppearance() throws {
        let result = NoteFolding.fold(
            "A janela dá para o jardim. As folhas novas chegam antes de setembro.\n\nUm detalhe **importante**. Rever o ==prazo==.",
            record: nil)
        let layout = try #require(MarkdownRows(result))
        let id = try #require(result.document.stretchIDs.first)
        for scheme in [ColorScheme.light, .dark] {
            func render(closed: Set<StretchID>) throws -> NSImage {
                let view = MarkdownRowsView(result: result, layout: layout, closed: closed, toggleTask: nil) { id, row in
                    ParagraphButton(id: id, row: row) {}
                }
                .stretchMarkdownStyle(.notePage)
                .frame(width: 360)
                .padding(32)
                .background(scheme == .light ? Color.white : .black)
                .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                return try #require(renderer.nsImage)
            }
            let open = try render(closed: [])
            let closed = try render(closed: [id])
            #expect(open.size.height > closed.size.height)
            for (state, image) in [("aberto", open), ("recolhido", closed)] {
                let tiff = try #require(image.tiffRepresentation)
                let bitmap = try #require(NSBitmapImageRep(data: tiff))
                Attachment.record(try #require(bitmap.representation(using: .png, properties: [:])), named: "nota-\(scheme)-\(state).png")
            }
        }
    }
}
