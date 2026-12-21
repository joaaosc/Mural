import Foundation
import StretchText
import Testing

@testable import MuralKit

@Suite("Sumário e busca da nota")
struct NoteReadingIndexTests {
    /// Uma nota com três níveis de título, parágrafos dobráveis (duas frases ou mais), lista, código e marca-texto.
    static let source = """
        # Visita à obra

        A visita é na segunda. Medir a parede norte antes do meio-dia.

        ## Materiais

        Levar as amostras de tecido. O leque de cores fica no carro.

        ### Tecidos

        - Linho
        - ==Algodão== cru

        ```swift
        let parede = 2.7
        ```

        ## Prazos

        Entrega na sexta. Cobrar o marceneiro sobre a parede do fundo.

        > Nada de **branco** frio.
        """

    static func index(_ source: String = source) -> NoteReadingIndex {
        NoteReadingIndex(result: NoteFolding.fold(source, record: nil))
    }

    /// O texto da nota de exemplo dos testes de interface: listas longas entre os parágrafos dobráveis.
    static let longSource: String = {
        func list(_ prefix: String) -> String { (1...22).map { "- \(prefix) \($0) da lista" }.joined(separator: "\n") }
        return [
            "# Diário da obra",
            "A visita é na segunda. Medir a parede norte antes do meio-dia.",
            "## Materiais",
            list("Material"),
            "## Prazos",
            "Entrega na sexta. Cobrar o marceneiro sobre a parede do fundo.",
            list("Prazo"),
            "## Fechamento",
            "Texto ==marcado== no fim, com **negrito**, *itálico*, ~~tachado~~ e `código`.",
        ].joined(separator: "\n\n")
    }()

    @Test("Numa nota longa, com listas entre os parágrafos, a busca acha o que só está na segunda frase de um parágrafo dobrado")
    func longNoteFindsTheHiddenSentence() {
        let index = Self.index(Self.longSource)
        let outcome = index.search("marceneiro")
        #expect(outcome.hits.count == 1)
        #expect(outcome.hits.first?.sectionTitle == "Prazos")
        #expect(outcome.stretchesToOpen.count == 1)
        #expect(index.search("parede").hits.count == 2)
    }

    @Test("A forma longa mantém blocos, dobras e identificadores do leitor")
    func expandedBlocksMatchReader() {
        let result = NoteFolding.fold(Self.source, record: nil)
        var state = StretchState(document: result.document)
        for id in result.document.stretchIDs { state.toggle(id) }
        #expect(NoteReadingIndex(result: result).blocks == ReadingBlock.blocks(for: result, state: state))
    }

    @Test("A última frase de vinte mil linhas continua pesquisável e abre a dobra correta")
    func lastOfTenThousandParagraphs() throws {
        let source = String(repeating: "Primeira frase. Segunda frase.\n\n", count: 9_999) + "## Fim\nÚltima frase. Alvo 🎯."
        let index = Self.index(source)
        #expect(index.blocks.count == 10_001)
        let hit = try #require(index.search("Alvo").hits.first)
        #expect(hit.match.block == index.blocks.last?.id)
        #expect(hit.sectionTitle == "Fim")
        #expect(index.stretch(ofBlock: hit.match.block) == StretchID.root(9_999))
        #expect(index.blocks.last?.text == "Última frase. Alvo 🎯.")
    }

    // MARK: Sumário

    @Test("Os títulos viram linhas com o nível relativo e o texto sem a marcação")
    func headingsOutline() {
        let index = Self.index()
        #expect(index.headings.map(\.title) == ["Visita à obra", "Materiais", "Tecidos", "Prazos"])
        #expect(index.headings.map(\.level) == [0, 1, 2, 1])
        #expect(index.headings.map(\.hasChildren) == [true, true, false, false])
        #expect(index.headings.map(\.id) == [0, 1, 2, 3])
        // Âncoras em ordem crescente, que é o que a busca binária do título atual exige.
        #expect(index.headings.map(\.block) == index.headings.map(\.block).sorted())
    }

    @Test("Nota que só usa títulos de nível 2 e 3 começa a árvore na raiz, e um salto de nível vira um nível só")
    func relativeLevels() {
        let index = Self.index("## Um\n\n#### Fundo\n\n## Dois\n\n### Três")
        #expect(index.headings.map(\.level) == [0, 1, 0, 1])
        #expect(index.headings.map(\.hasChildren) == [true, false, true, false])
    }

    @Test("Título com marcação em linha e título vazio")
    func headingTitles() {
        let index = Self.index("# **Negrito** e `código`\n\n#\n\n# ==Marca== feita")
        #expect(index.headings.map(\.title) == ["Negrito e código", NoteReadingIndex.untitled, "Marca feita"])
    }

    @Test("Nota sem título não tem sumário")
    func noHeadings() {
        let index = Self.index("Só um parágrafo. Com duas frases.")
        #expect(index.headings.isEmpty)
        #expect(index.headingID(containing: 0) == nil)
    }

    @Test("O título atual é o último que começou até o primeiro bloco à vista")
    func currentHeading() throws {
        let index = Self.index()
        let blocks = index.headings.map(\.block)
        #expect(index.headingID(containing: blocks[0]) == 0)
        #expect(index.headingID(containing: blocks[1] - 1) == 0)
        #expect(index.headingID(containing: blocks[1]) == 1)
        #expect(index.headingID(containing: blocks[2] + 1) == 2)
        #expect(index.headingID(containing: Int.max) == 3)
        #expect(index.headingID(containing: -1) == nil)
    }

    @Test("Recolher uma linha esconde os filhos dela, e o caminho até a linha atual sai dos ancestrais")
    func collapsing() {
        let index = Self.index()
        #expect(index.visibleHeadings(collapsed: []).map(\.id) == [0, 1, 2, 3])
        #expect(index.visibleHeadings(collapsed: [1]).map(\.id) == [0, 1, 3])
        #expect(index.visibleHeadings(collapsed: [0]).map(\.id) == [0])
        #expect(index.ancestorIDs(of: 2) == [1, 0])
        #expect(index.ancestorIDs(of: 3) == [0])
        #expect(index.ancestorIDs(of: 0).isEmpty)
        #expect(index.ancestorIDs(of: 99).isEmpty)
    }

    // MARK: Busca

    @Test("Acha também no texto escondido atrás da frase curta, e diz quais trechos precisam abrir")
    func searchFindsInsideFoldedParagraphs() throws {
        let index = Self.index()
        // "marceneiro" só existe na segunda frase do parágrafo dobrado de "Prazos".
        let outcome = index.search("marceneiro")
        #expect(outcome.hits.count == 1)
        let hit = try #require(outcome.hits.first)
        #expect(hit.sectionTitle == "Prazos")
        #expect(hit.snippet.contains("marceneiro"))
        let stretch = try #require(index.stretch(ofBlock: hit.match.block))
        #expect(outcome.stretchesToOpen == [stretch])
    }

    @Test("Achado em bloco que não dobra não pede trecho aberto; ignora acento e caixa")
    func searchInPlainBlocks() {
        let index = Self.index()
        let outcome = index.search("ALGODAO")
        #expect(outcome.hits.count == 1)
        #expect(outcome.stretchesToOpen.isEmpty)
        #expect(outcome.hits.first?.sectionTitle == "Tecidos")
    }

    @Test("A busca olha o texto exibido: o endereço do link e os == do marca-texto não são achados")
    func searchIgnoresMarkup() {
        let index = Self.index("Veja [o guia](https://exemplo.org/segredo) e ==marque== isto.")
        #expect(index.search("segredo").hits.isEmpty)
        #expect(index.search("==").hits.isEmpty)
        #expect(index.search("guia").hits.count == 1)
        #expect(index.search("marque").hits.count == 1)
    }

    @Test("Os achados seguem a ordem do texto e contam todas as ocorrências; a consulta vazia não acha nada")
    func searchOrderAndCount() {
        let index = Self.index()
        let outcome = index.search("parede")
        // Parágrafo de "Visita", código e parágrafo de "Prazos".
        #expect(outcome.hits.count == 3)
        #expect(outcome.hits.map(\.id) == [0, 1, 2])
        #expect(outcome.hits.map(\.match.block) == outcome.hits.map(\.match.block).sorted())
        #expect(index.search("   ").hits.isEmpty)
        #expect(index.search("").stretchesToOpen.isEmpty)
        #expect(index.search("zzzz").hits.isEmpty)
    }

    @Test("O teto de achados corta a lista e avisa")
    func searchCap() {
        let source = (1...30).map { "Linha \($0) com palavra." }.joined(separator: "\n\n")
        let index = Self.index(source)
        let capped = index.search("palavra", limit: 10)
        #expect(capped.hits.count == 10)
        #expect(capped.isCapped)
        let all = index.search("palavra")
        #expect(all.hits.count == 30)
        #expect(!all.isCapped)
    }

    @Test("O trecho em volta do achado leva reticências onde o texto continua e junta as quebras de linha")
    func snippetShape() {
        let text = Array("Antes do achado\ncom quebra e depois do achado vem muito mais texto para cortar o final da linha longa")
        let snippet = NoteReadingIndex.snippet(in: text, around: 20..<25, before: 5, after: 10)
        #expect(snippet.hasPrefix("…"))
        #expect(snippet.hasSuffix("…"))
        #expect(!snippet.contains("\n"))
        #expect(NoteReadingIndex.snippet(in: Array("curto"), around: 0..<5) == "curto")
        // Posição fora do texto não derruba: devolve vazio.
        #expect(NoteReadingIndex.snippet(in: Array("curto"), around: 3..<99) == "")
    }
}
