import MuralKit
import StretchText
import StretchTextUI
import SwiftUI
import Testing

@testable import MuralEditorKit

@MainActor
struct MarkdownRowsTests {
    @Test("Notas pequenas continuam no leitor integral")
    func smallNote() {
        #expect(MarkdownRows(NoteFolding.unfolded("Uma nota.")) == nil)
    }

    @Test("A última dobra da nota longa usa o ID do documento, inclusive depois de sair da tela")
    func lastFold() throws {
        let text = String(repeating: "Primeira. Segunda.\n\n", count: 10_000)
        let result = NoteFolding.fold(text, record: nil)
        let layout = try #require(MarkdownRows(result))
        let last = try #require(layout.rows.last)
        #expect(layout.rows.count == 10_000)
        let local = last.fold(in: result)
        let stretch = try #require(layout.index.stretch(ofBlock: last.id.block))
        #expect(stretch == result.document.stretchIDs.last)
        let first = try #require(local.document.stretchIDs.first)
        #expect(last.state(for: local, isOpen: true).visibleText(of: first) == "Primeira. Segunda.")
        #expect(last.state(for: local, isOpen: false).visibleText(of: first) == "Primeira.")
        #expect(last.state(for: local, isOpen: true).visibleText(of: first) == "Primeira. Segunda.")
    }

    @Test("Só a nota curta com parágrafo dobrável usa o controle por linha, sem rolagem lazy")
    func shortFold() throws {
        let result = NoteFolding.fold("# Nota\n\nPrimeira. Segunda.", record: nil)
        let layout = try #require(MarkdownRows(result))
        #expect(!layout.isLong)
        let last = try #require(layout.rows.last)
        #expect(layout.index.stretch(ofBlock: last.id.block) == result.document.stretchIDs.first)
        #expect(layout.anchor(block: last.id.block, offset: 0) == last.id)
        #expect(layout.index.stretch(ofBlock: 0) == nil)
    }

    @Test("A continuação da lista mantém contexto e a tarefa e o realce mantêm a posição global")
    func continuation() throws {
        let text = String(repeating: "- item\n", count: 200) + "- [ ] passo\n\n    continuação\n\n# Fim"
        let result = NoteFolding.unfolded(text)
        let layout = try #require(MarkdownRows(result))
        let row = layout.rows[200]
        let local = row.fold(in: result)
        let blocks = ReadingBlock.blocks(for: local, state: StretchState(document: local.document))
        #expect(blocks.count == 2)
        #expect(blocks.first?.kind == .listItem(marker: .task(isDone: false), depth: 0))
        #expect(row.id.block + blocks[1].id == row.lastBlock)
        #expect(layout.anchor(block: row.lastBlock, offset: 0) == row.id)
        let mark = ReadingHighlight(block: row.lastBlock, range: 1..<4)
        #expect(row.highlights(in: [row.lastBlock: [mark]]).first?.block == blocks[1].id)
        #expect(layout.rows.last?.id.block == layout.index.headings.last?.block)
    }

    @Test("Uma lista com dez mil continuações não se concentra em uma linha da tela")
    func longContinuation() throws {
        let text = "- [ ] tarefa\n\n" + String(repeating: "    continuação\n\n", count: 10_000)
        let result = NoteFolding.unfolded(text)
        let layout = try #require(MarkdownRows(result))
        #expect(layout.rows.count == 10_000)
        let last = try #require(layout.rows.last)
        #expect(last.leadingIndent > 0)
        #expect(last.fold(in: result).segmentation.source == "continuação")
        #expect(layout.anchor(block: last.lastBlock, offset: 0) == last.id)
    }

    @Test("Um parágrafo de vinte mil linhas só expõe as partes adicionais quando aberto")
    func singleLongParagraph() throws {
        let text = String(repeating: "Uma frase. Outra frase.\n", count: 20_000)
        let layout = try #require(MarkdownRows(NoteFolding.fold(text, record: nil)))
        let id = try #require(layout.index.blocks.first?.stretch)
        #expect(layout.visibleRows(closed: [id]).count == 1)
        #expect(layout.visibleRows(closed: []).count > 400)
        #expect(layout.rows.compactMap(\.literal).joined(separator: "\n") + "\n" == text)
    }

    @Test("Uma citação longa mantém o tipo e as quebras na última parte")
    func quote() throws {
        let text = String(repeating: "> Texto da citação\n", count: 20_000)
        let layout = try #require(MarkdownRows(NoteFolding.unfolded(text)))
        #expect(layout.rows.count > 400)
        #expect(layout.rows.last?.kind == .blockQuote)
        #expect(layout.rows.compactMap(\.literal).joined(separator: "\n") == layout.index.blocks.first?.text)
    }

    @Test("O código preserva linhas vazias, espaços e emoji e a busca alcança a última parte")
    func literal() throws {
        let text = String(repeating: "print(🧑🏽‍💻)  \n\n", count: 10_000) + "FIM"
        let layout = try #require(MarkdownRows(NoteFolding.unfolded("```swift\n" + text + "\n```")))
        #expect(layout.rows.count > 400)
        #expect(layout.rows.compactMap(\.literal).joined(separator: "\n") == text)
        #expect(layout.anchor(block: 0, offset: text.count - 1) == layout.rows.last?.id)
    }
}
