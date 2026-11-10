import MuralKit
import StretchText
import StretchTextUI
import Testing

@testable import Mural

/// Todos os formatos que a barra do editor insere, lidos como a página de leitura e o cartão do mural os leem: os dois usam o
/// mesmo leitor (`StretchMarkdownView`), então o que se confere aqui é o que ele entende e se o estilo do app pinta cada coisa.
@MainActor
@Suite("Formatos da nota na leitura e no cartão")
struct NoteFormatsTests {
    static let sample = """
        # Título um

        ## Título dois

        ### Título três

        Texto com ==marca==, **negrito**, *itálico*, ~~tachado~~, `código` e [link](https://example.com).

        - item da lista
        - [ ] tarefa a fazer
        - [x] tarefa feita
        1. primeiro passo

        > Citação do cliente.

        ---

        ```swift
        let altura = 2.7

        let largura = 3
        ```

        | Item | Valor |
        | --- | --- |
        | Luz | Quente |
        """

    static func blocks() -> [ReadingBlock] {
        let result = NoteFolding.fold(sample, record: nil)
        return ReadingBlock.blocks(for: result, state: StretchState(document: result.document))
    }

    @Test("Cada formato da barra vira o bloco certo, inteiro")
    func everyFormatBecomesItsBlock() {
        let kinds = Self.blocks().map(\.kind)
        #expect(
            kinds == [
                .heading(level: 1), .heading(level: 2), .heading(level: 3), .paragraph,
                .listItem(marker: .bullet, depth: 0), .listItem(marker: .task(isDone: false), depth: 0),
                .listItem(marker: .task(isDone: true), depth: 0), .listItem(marker: .ordered(1), depth: 0),
                .blockQuote, .thematicBreak, .codeBlock(language: "swift"), .table,
            ])
    }

    @Test("A marcação em linha não aparece crua no texto que a tela mostra")
    func inlineMarkupIsNotShownRaw() throws {
        let paragraph = try #require(Self.blocks().first { $0.kind == .paragraph })
        #expect(paragraph.plainText == "Texto com marca, negrito, itálico, tachado, código e link.")
    }

    @Test("O código mantém a linha em branco de dentro da cerca e fica sem as cercas")
    func codeBlockKeepsItsBlankLine() throws {
        let code = try #require(Self.blocks().first { $0.kind == .codeBlock(language: "swift") })
        #expect(code.text == "let altura = 2.7\n\nlet largura = 3")
    }

    @Test("A tabela chega como as linhas da origem: o pacote de texto não a desenha em grade")
    func tableIsVerbatim() throws {
        let table = try #require(Self.blocks().first { $0.kind == .table })
        #expect(table.text == "| Item | Valor |\n| --- | --- |\n| Luz | Quente |")
    }

    @Test("A página, o cartão e a abertura de lista pintam o marca-texto com a mesma cor")
    func stylesAgreeOnTheMark() {
        let page = StretchMarkdownStyle.notePage
        let card = StretchMarkdownStyle.paperCard
        #expect(page.markColor == card.markColor, "a mesma cor do marca-texto na leitura e no cartão")
        #expect(StretchMarkdownStyle.checklistIntro.markColor == page.markColor)
    }

    @Test("O cartão tem fonte de título para os três níveis da barra, como a página")
    func cardHasHeadingsForTheThreeLevels() {
        #expect(StretchMarkdownStyle.paperCard.headings.count >= 3)
        #expect(StretchMarkdownStyle.notePage.headings.count >= 3)
    }
}
