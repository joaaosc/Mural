import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct SearchIndexTests {
    private let boardA = BoardID()
    private let boardB = BoardID()
    private let old = Date(timeIntervalSince1970: 1_000)
    private let recent = Date(timeIntervalSince1970: 2_000)

    private func card(
        _ board: BoardID, name: String = "Casa", _ title: String, kind: ItemKind = .text, path: [String] = [],
        color: TagColor? = nil, tags: [String] = [], fields: [SearchField: String] = [:], at date: Date? = nil
    ) -> SearchDocument {
        var all = fields
        all[.title] = title
        if !tags.isEmpty { all[.tags] = tags.joined(separator: "\n") }
        return SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: name, kind: .card(kind), title: title, path: path,
            parentID: nil, colorTag: color, tags: tags, fields: all, updatedAt: date ?? old)
    }

    private func index(_ documents: [SearchDocument]) async -> SearchIndex {
        let index = SearchIndex()
        for id in Set(documents.map(\.boardID)) {
            await index.replace(boardID: id, documents: documents.filter { $0.boardID == id })
        }
        return index
    }

    private func titles(_ results: SearchResults) -> [String] {
        results.groups.flatMap(\.hits).map(\.document.title)
    }

    private func titles(_ documents: [SearchDocument], _ query: String) async -> [String] {
        await titles(index(documents).search(SearchQuery(parsing: query)))
    }

    // MARK: Retrocompatibilidade da linguagem da consulta

    /// Mural pequeno e variado: títulos únicos (sem empate total, para a ordem não depender de ids) e datas em três níveis.
    private func goldenCorpus() -> [SearchDocument] {
        let mid = Date(timeIntervalSince1970: 1_500)
        func board(_ id: BoardID, _ name: String, at date: Date) -> SearchDocument {
            SearchDocument(
                id: .board(id), boardID: id, boardName: name, kind: .board, title: name, path: [], parentID: nil,
                colorTag: nil, tags: [], fields: [.title: name], updatedAt: date)
        }
        let free = SearchDocument(
            id: .freeText(boardA, UUID()), boardID: boardA, boardName: "Casa", kind: .freeText, title: "Gato livre", path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.text: "gato solto no jardim"], updatedAt: mid)
        return [
            card(boardA, "Receita de bolo", tags: ["cozinha"], fields: [.text: "farinha ovos acucar gato"], at: old),
            card(boardA, "Gato preto", kind: .sticky, tags: ["animais", "noite"], fields: [.text: "miar a noite"], at: recent),
            card(
                boardA, "Compras", kind: .checklist, path: ["Mercado"], fields: [.checklist: "leite pao gato racao foo:bar"], at: mid),
            card(boardA, "Foto do gato", kind: .image, color: .blue, tags: ["animais"], fields: [.caption: "Gato no sofa"], at: old),
            free, board(boardA, "Casa", at: recent),
            card(
                boardB, name: "Trabalho", "Site da empresa", kind: .link,
                fields: [.link: "https://example.com Empresa Exemplo"], at: recent),
            card(
                boardB, name: "Trabalho", "Reunião", path: ["Projetos", "Cliente"], tags: ["trabalho"],
                fields: [.text: "pauta do gato e do cachorro"], at: mid),
            card(
                boardB, name: "Trabalho", "Cachorro", kind: .image, color: .green,
                fields: [.caption: "cachorro no parque tipo:xyz"], at: old),
            card(boardB, name: "Trabalho", "Ideias", kind: .sticky, tags: ["Animais"], fields: [.text: "gato ou cachorro"], at: recent),
            board(boardB, "Trabalho", at: old),
        ]
    }

    /// Fixa ordem e resultado de consultas que já funcionavam antes de OU, escopo por campo e filtros de conteúdo existirem:
    /// a linguagem nova não pode mudar nenhuma delas.
    @Test func consultasAntigasMantemResultadoEOrdem() async {
        let built = await index(goldenCorpus())
        let expected: [(query: String, titles: [String])] = [
            // Os resultados saem agrupados por mural (na ordem do melhor resultado de cada um), e dentro do grupo em ordem de pontos.
            ("gato", ["Gato preto", "Gato livre", "Foto do gato", "Compras", "Receita de bolo", "Ideias", "Reunião"]),
            ("gato cachorro", ["Ideias", "Reunião"]),
            ("gato -cachorro", ["Gato preto", "Gato livre", "Foto do gato", "Compras", "Receita de bolo"]),
            ("\"Gato no sofá\"", ["Foto do gato"]),
            ("\"gato ou cachorro\"", ["Ideias"]),
            ("tag:animais", ["Gato preto", "Foto do gato", "Ideias"]),
            ("tag:anim gato", ["Gato preto", "Foto do gato", "Ideias"]),
            ("mural:trabalho", ["Trabalho", "Ideias", "Site da empresa", "Reunião", "Cachorro"]),
            ("mural:casa gato", ["Gato preto", "Gato livre", "Foto do gato", "Compras", "Receita de bolo"]),
            ("pasta:cliente", ["Reunião"]),
            ("tipo:nota gato", ["Reunião", "Receita de bolo"]),
            ("tipo:foto", ["Cachorro", "Foto do gato"]),
            ("cor:azul", ["Foto do gato"]),
            ("cor:verde cachorro", ["Cachorro"]),
            ("tipo:texto", ["Gato livre"]),
            ("gato tag:animais tipo:postit", ["Gato preto", "Ideias"]),
            ("foo:bar", ["Compras"]),
            ("tipo:xyz", ["Cachorro"]),
            ("-gato", ["Casa", "Trabalho", "Site da empresa", "Cachorro"]),
            ("gato ou cachorro", ["Ideias"]),
            ("Gato PRETO", ["Gato preto"]),
        ]
        for (query, titles) in expected {
            #expect(self.titles(await built.search(SearchQuery(parsing: query))) == titles, "\(query)")
        }
        // A pontuação e o campo do trecho também ficam como estavam.
        let hits = await built.search(SearchQuery(parsing: "gato")).groups.flatMap(\.hits)
        #expect(
            hits.map { "\($0.document.title)|\($0.score)|\($0.field?.rawValue ?? "-")" } == [
                "Gato preto|40|-", "Gato livre|40|text", "Foto do gato|20|caption", "Compras|5|checklist", "Receita de bolo|5|text",
                "Ideias|5|text", "Reunião|5|text",
            ])
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "cachorro")) == [boardB])
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "gato")) == [boardA, boardB])
    }

    // MARK: OU

    @Test func ouDevolveQuemCasaComQualquerLado() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "gato"]), card(boardA, "Dois", fields: [.text: "cachorro"]),
            card(boardA, "Tres", fields: [.text: "peixe"]),
        ]
        #expect(await titles(docs, "gato OU cachorro").sorted() == ["Dois", "Um"])
        #expect(await titles(docs, "gato OR cachorro").sorted() == ["Dois", "Um"])
        #expect(await titles(docs, "gato|cachorro").sorted() == ["Dois", "Um"])
        // Em minúsculas é só uma palavra: ninguém tem "ou" no texto.
        #expect(await titles(docs, "gato ou cachorro").isEmpty)
    }

    @Test func eImplicitoPrendeMaisQueOu() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "casa jardim"]), card(boardA, "Dois", fields: [.text: "casa"]),
            card(boardA, "Tres", fields: [.text: "quintal"]), card(boardA, "Quatro", fields: [.text: "jardim"]),
        ]
        #expect(await titles(docs, "casa jardim OU quintal").sorted() == ["Tres", "Um"])
    }

    @Test func exclusaoETagValemEmCadaLadoDoOu() async {
        let docs = [
            card(boardA, "Um", tags: ["viagem"], fields: [.text: "gato"]), card(boardA, "Dois", fields: [.text: "gato rascunho"]),
            card(boardA, "Tres", tags: ["viagem"], fields: [.text: "peixe"]), card(boardA, "Quatro", fields: [.text: "peixe"]),
        ]
        // Lado 1: gato sem rascunho. Lado 2: etiqueta viagem.
        #expect(await titles(docs, "gato -rascunho OU tag:viagem").sorted() == ["Tres", "Um"])
        #expect(await titles(docs, "tag:viagem peixe OU gato -rascunho").sorted() == ["Tres", "Um"])
    }

    @Test func ouPontuaPeloMelhorLadoSemSomar() async throws {
        let docs = [card(boardA, "gato", fields: [.text: "cachorro"])]
        let hit = try #require(await index(docs).search(SearchQuery(parsing: "gato OU cachorro")).groups.first?.hits.first)
        #expect(hit.score == 40)
    }

    @Test func ouRealcaOQueCasouNosLadosQueCasaram() async throws {
        let docs = [
            card(boardA, "Um", fields: [.text: "um gato aqui"]), card(boardA, "Dois", fields: [.text: "um cachorro ali"]),
            card(boardA, "Tres", fields: [.text: "gato e cachorro e gato"]),
        ]
        let hits = await index(docs).search(SearchQuery(parsing: "gato OU cachorro")).groups.flatMap(\.hits)
        func marked(_ title: String) throws -> [String] {
            let snippet = try #require(hits.first { $0.document.title == title }?.snippet)
            return snippet.matches.map { String(snippet.text[$0]) }
        }
        #expect(try marked("Um") == ["gato"])
        #expect(try marked("Dois") == ["cachorro"])
        #expect(try marked("Tres") == ["gato", "cachorro", "gato"])
    }

    @Test func ouTambemValeParaAGaleria() async {
        let docs = [card(boardA, name: "A", "x", fields: [.text: "gato"]), card(boardB, name: "B", "y", fields: [.text: "cachorro"])]
        let ids = await index(docs).boardIDs(matching: SearchQuery(parsing: "gato OU cachorro"))
        #expect(ids == [boardA, boardB])
    }

    @Test func ouComUmLadoSemTermoBuscaSoOOutro() async {
        let docs = [card(boardA, "Um", fields: [.text: "gato"]), card(boardA, "Dois", fields: [.text: "peixe"])]
        #expect(await titles(docs, "gato OU tag:") == ["Um"])
    }

    // MARK: Escopo por campo

    @Test func tituloSoAchaNoTitulo() async {
        let docs = [card(boardA, "Casa grande", fields: [.text: "jardim"]), card(boardA, "Outro", fields: [.text: "casa"])]
        #expect(await titles(docs, "título:casa") == ["Casa grande"])
        #expect(await titles(docs, "titulo:jardim").isEmpty)
        #expect(await titles(docs, "title:casa") == ["Casa grande"])
        #expect(await titles(docs, "casa").sorted() == ["Casa grande", "Outro"])
    }

    @Test func textoLegendaELinkSoAchamNoProprioCampo() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "gato", .caption: "sofá"]),
            card(boardA, "Dois", fields: [.caption: "gato", .link: "https://example.com Exemplo"]),
            card(boardA, "gato", fields: [:]),
        ]
        #expect(await titles(docs, "texto:gato") == ["Um"])
        #expect(await titles(docs, "legenda:gato") == ["Dois"])
        #expect(await titles(docs, "caption:sofa") == ["Um"])
        #expect(await titles(docs, "link:example") == ["Dois"])
        #expect(await titles(docs, "link:gato").isEmpty)
        #expect(await titles(docs, "gato").count == 3)
    }

    @Test func campoComFraseExigeAsPalavrasJuntasNoCampo() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "em casa andamento", .caption: "em andamento"]),
            card(boardA, "Dois", fields: [.text: "em andamento"]),
        ]
        #expect(await titles(docs, "texto:\"em andamento\"") == ["Dois"])
    }

    @Test func campoCombinaComExclusaoEtiquetaEOu() async {
        let docs = [
            card(boardA, "Gato preto", tags: ["x"]), card(boardA, "Gato branco", tags: ["x"]),
            card(boardA, "Cachorro", fields: [.text: "peixe"]), card(boardA, "Sem etiqueta"),
        ]
        #expect(await titles(docs, "título:gato -preto tag:x") == ["Gato branco"])
        #expect(await titles(docs, "título:gato -preto OU texto:peixe").sorted() == ["Cachorro", "Gato branco"])
    }

    @Test func campoPontuaPeloPesoDoCampo() async {
        let docs = [
            card(boardA, "gato"), card(boardA, "meu gato"), card(boardA, "a", fields: [.caption: "gato"]),
            card(boardA, "b", fields: [.text: "gato"]),
        ]
        let built = await index(docs)
        func scores(_ query: String) async -> [Int] {
            await built.search(SearchQuery(parsing: query)).groups.flatMap(\.hits).map(\.score)
        }
        #expect(await scores("título:gato") == [40, 20])
        #expect(await scores("legenda:gato") == [10])
        #expect(await scores("texto:gato") == [5])
    }

    @Test func campoRealcaSoNoProprioCampo() async throws {
        let docs = [card(boardA, "Gato", fields: [.text: "um gato aqui"])]
        let built = await index(docs)
        let byText = try #require(await built.search(SearchQuery(parsing: "texto:gato")).groups.first?.hits.first)
        #expect(byText.titleMatches.isEmpty)
        #expect(byText.field == .text)
        let byTitle = try #require(await built.search(SearchQuery(parsing: "título:gato")).groups.first?.hits.first)
        #expect(byTitle.titleMatches.map { String(byTitle.document.title[$0]) } == ["Gato"])
        #expect(byTitle.field == nil)
        #expect(byTitle.snippet == nil)
    }

    // MARK: Filtros de conteúdo

    /// Mural montado de verdade (e não documento à mão), para o teste também cobrir a extração dos dados do filtro.
    private func contentIndex() async -> SearchIndex {
        func list(_ title: String, _ entries: [ChecklistEntry]) -> BoardItem {
            BoardItem(
                kind: .checklist, title: title,
                checklist: ChecklistDocument(title: title, sections: [ChecklistSection(title: "S", entries: entries)]))
        }
        let items = [
            BoardItem(
                kind: .text, title: "Com anexo", attachments: [NoteAttachment(fileName: "x.png", pixelWidth: 1, pixelHeight: 1)]),
            BoardItem(kind: .text, title: "Sem nada"),
            BoardItem(kind: .link, title: "Site", link: LinkInfo(url: URL(string: "https://example.com")!)),
            BoardItem(kind: .text, title: "Etiquetado", tags: ["x"]),
            BoardItem(kind: .image, title: "Foto", caption: "praia"),
            list("Mista", [ChecklistEntry(text: "a", isDone: true), ChecklistEntry(text: "b")]),
            list("Abertas", [ChecklistEntry(text: "c")]),
            list("Feitas", [ChecklistEntry(text: "d", isDone: true)]),
            BoardItem(kind: .checklist, title: "Vazia", checklist: ChecklistDocument(title: "Vazia", sections: [])),
            BoardItem(kind: .pdf, title: "Lido", highlights: [PDFHighlight(page: 0, start: 0, length: 4, text: "Lido")]),
            BoardItem(kind: .pdf, title: "Sem marca"),
        ]
        let index = SearchIndex()
        await index.replace(boardID: boardA, board: Board(items: items), name: "Casa", updatedAt: old)
        return index
    }

    private func found(_ index: SearchIndex, _ query: String) async -> [String] {
        await titles(index.search(SearchQuery(parsing: query))).sorted()
    }

    @Test func temAnexoLinkEtiquetaELegenda() async {
        let built = await contentIndex()
        #expect(await found(built, "tem:anexo") == ["Com anexo"])
        #expect(await found(built, "has:attachment") == ["Com anexo"])
        #expect(await found(built, "tem:link") == ["Site"])
        #expect(await found(built, "tem:etiqueta") == ["Etiquetado"])
        #expect(await found(built, "has:tag") == ["Etiquetado"])
        #expect(await found(built, "tem:legenda") == ["Foto"])
        #expect(await found(built, "tem:destaque") == ["Lido"])
        #expect(await found(built, "has:highlight") == ["Lido"])
    }

    @Test func temTarefaEEstadoDaTarefa() async {
        let built = await contentIndex()
        #expect(await found(built, "tem:tarefa") == ["Abertas", "Feitas", "Mista"])
        #expect(await found(built, "has:task") == ["Abertas", "Feitas", "Mista"])
        #expect(await found(built, "tarefa:aberta") == ["Abertas", "Mista"])
        #expect(await found(built, "task:open") == ["Abertas", "Mista"])
        #expect(await found(built, "tarefa:feita") == ["Feitas", "Mista"])
        #expect(await found(built, "task:done") == ["Feitas", "Mista"])
    }

    @Test func filtroDeConteudoValorDesconhecidoNaoFiltraNada() async {
        let built = await contentIndex()
        // Vira a palavra "tem:xyz", que nenhum cartão tem: nada casa, em vez de ignorar o filtro e devolver tudo.
        #expect(await found(built, "tem:xyz").isEmpty)
    }

    @Test func filtroDeConteudoCombinaComExclusaoEtiquetaEOu() async {
        let built = await contentIndex()
        #expect(await found(built, "tem:tarefa -mista") == ["Abertas", "Feitas"])
        #expect(await found(built, "tarefa:aberta tarefa:feita") == ["Mista"])
        #expect(await found(built, "tem:etiqueta tag:x") == ["Etiquetado"])
        #expect(await found(built, "tem:anexo OU tem:link") == ["Com anexo", "Site"])
        #expect(await found(built, "tem:legenda OU tarefa:feita -mista") == ["Feitas", "Foto"])
    }

    @Test func consultaVaziaDevolveVazio() async {
        let results = await index([card(boardA, "x")]).search(SearchQuery(parsing: " "))
        #expect(results == .empty)
    }

    @Test func termosSaoCombinadosComE() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "gato preto"]), card(boardA, "Dois", fields: [.text: "gato branco"]),
        ]
        #expect(await titles(docs, "gato preto") == ["Um"])
        #expect(await titles(docs, "gato").count == 2)
    }

    @Test func exclusaoRemove() async {
        let docs = [card(boardA, "Um", fields: [.text: "gato preto"]), card(boardA, "Dois", fields: [.text: "gato branco"])]
        #expect(await titles(docs, "gato -preto") == ["Dois"])
    }

    @Test func fraseExigeAsPalavrasJuntas() async {
        let docs = [card(boardA, "Um", fields: [.text: "em casa andamento"]), card(boardA, "Dois", fields: [.text: "em andamento"])]
        #expect(await titles(docs, "\"em andamento\"") == ["Dois"])
    }

    @Test func etiquetaCasaPorPrefixoENaoNoMeio() async {
        let docs = [card(boardA, "Um", tags: ["Viagem de férias"]), card(boardA, "Dois", tags: ["Minha viagem"])]
        #expect(await titles(docs, "tag:viag") == ["Um"])
        #expect(await titles(docs, "tag:\"viagem de\"") == ["Um"])
    }

    @Test func filtroDeMural() async {
        let docs = [card(boardA, name: "Casa", "Um"), card(boardB, name: "Trabalho", "Dois")]
        #expect(await titles(docs, "mural:trab") == ["Dois"])
    }

    @Test func filtroDePasta() async {
        let docs = [card(boardA, "Um", path: ["Projetos", "Cliente"]), card(boardA, "Dois")]
        #expect(await titles(docs, "pasta:client") == ["Um"])
    }

    @Test func filtroDeTipo() async {
        let free = SearchDocument(
            id: .freeText(boardA, UUID()), boardID: boardA, boardName: "Casa", kind: .freeText, title: "Livre", path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.text: "Livre"], updatedAt: old)
        let board = SearchDocument(
            id: .board(boardA), boardID: boardA, boardName: "Casa", kind: .board, title: "Casa", path: [], parentID: nil,
            colorTag: nil, tags: [], fields: [.title: "Casa"], updatedAt: old)
        let docs = [card(boardA, "Nota", kind: .text), card(boardA, "Foto", kind: .image), free, board]
        #expect(await titles(docs, "tipo:nota") == ["Nota"])
        #expect(await titles(docs, "tipo:foto") == ["Foto"])
        #expect(await titles(docs, "tipo:texto") == ["Livre"])
        #expect(await titles(docs, "tipo:pasta").isEmpty)
    }

    @Test func filtroDeCor() async {
        let docs = [card(boardA, "Azul", color: .blue), card(boardA, "Sem cor")]
        #expect(await titles(docs, "cor:azul") == ["Azul"])
    }

    @Test func pontuacaoTituloAcimaDeEtiqueta() async {
        let docs = [card(boardA, "Outro", tags: ["gato"]), card(boardA, "gato")]
        #expect(await titles(docs, "gato") == ["gato", "Outro"])
    }

    @Test func pontuacaoEtiquetaAcimaDeLegenda() async {
        let docs = [card(boardA, "Legenda", fields: [.caption: "gato"]), card(boardA, "Etiqueta", tags: ["gato"])]
        #expect(await titles(docs, "gato") == ["Etiqueta", "Legenda"])
    }

    @Test func pontuacaoLegendaAcimaDeCorpo() async {
        let docs = [card(boardA, "Corpo", fields: [.text: "gato"]), card(boardA, "Legenda", fields: [.caption: "gato"])]
        #expect(await titles(docs, "gato") == ["Legenda", "Corpo"])
    }

    @Test func pontuacaoTituloComecaAcimaDeTituloContem() async {
        let docs = [card(boardA, "Meu gato"), card(boardA, "Gato meu")]
        #expect(await titles(docs, "gato") == ["Gato meu", "Meu gato"])
    }

    @Test func valoresDaPontuacao() async throws {
        let docs = [card(boardA, "gato"), card(boardA, "meu gato"), card(boardA, "x", fields: [.text: "gato"])]
        let hits = await index(docs).search(SearchQuery(parsing: "gato")).groups.flatMap(\.hits)
        #expect(hits.map(\.score) == [40, 20, 5])
    }

    @Test func muralApareceQuandoONomeCasa() async throws {
        let board = SearchDocument(
            id: .board(boardA), boardID: boardA, boardName: "Viagem", kind: .board, title: "Viagem", path: [], parentID: nil,
            colorTag: nil, tags: [], fields: [.title: "Viagem"], updatedAt: old)
        let hit = try #require(await index([board]).search(SearchQuery(parsing: "viag")).groups.first?.hits.first)
        #expect(hit.score == 45)
    }

    @Test func desempatePorDataRecente() async {
        let docs = [card(boardA, "gato velho", at: old), card(boardA, "gato novo", at: recent)]
        #expect(await titles(docs, "gato") == ["gato novo", "gato velho"])
    }

    @Test func agrupaPorMuralNaOrdemDoMelhorHit() async {
        let docs = [
            card(boardA, name: "A", "fraco", fields: [.text: "gato"]), card(boardB, name: "B", "gato forte"),
            card(boardA, name: "A", "meu gato"),
        ]
        let results = await index(docs).search(SearchQuery(parsing: "gato"))
        #expect(results.groups.map(\.boardName) == ["B", "A"])
        #expect(results.groups[1].hits.map(\.document.title) == ["meu gato", "fraco"])
    }

    @Test func replaceSubstituiERemoveTira() async {
        let index = await index([card(boardA, "velho")])
        await index.replace(boardID: boardA, documents: [card(boardA, "novo")])
        #expect(await titles(index.search(SearchQuery(parsing: "velho"))).isEmpty)
        #expect(await titles(index.search(SearchQuery(parsing: "novo"))) == ["novo"])
        #expect(await index.indexedBoardIDs == [boardA])
        await index.remove(boardID: boardA)
        #expect(await index.indexedBoardIDs.isEmpty)
        #expect(await titles(index.search(SearchQuery(parsing: "novo"))).isEmpty)
    }

    @Test func replaceComMuralMontaDocumentos() async {
        let index = SearchIndex()
        await index.replace(boardID: boardA, board: Board(items: [BoardItem(kind: .text, title: "Receita")]), name: "Casa", updatedAt: old)
        #expect(await titles(index.search(SearchQuery(parsing: "receita"))) == ["Receita"])
    }

    @Test func limiteCortaETruncaEContaTotal() async {
        let docs = (0..<5).map { card(boardA, "gato \($0)") }
        let results = await index(docs).search(SearchQuery(parsing: "gato"), limit: 3)
        #expect(results.groups.flatMap(\.hits).count == 3)
        #expect(results.totalHits == 5)
        #expect(results.isTruncated)
        let all = await index(docs).search(SearchQuery(parsing: "gato"), limit: 5)
        #expect(!all.isTruncated)
    }

    @Test func resumoDeEtiquetasContaEOrdena() async {
        let docs = [
            card(boardA, "1", tags: ["Viagem", "Casa"]), card(boardA, "2", tags: ["viagem"]),
            card(boardB, "3", tags: ["VIAGEM", "Árvore"]),
        ]
        let summary = await index(docs).tagSummary()
        #expect(summary.map(\.count) == [3, 1, 1])
        #expect(summary[0].id == "viagem")
        #expect(summary.map(\.name).dropFirst() == ["Árvore", "Casa"])
    }

    @Test func trechoTemJanelaDe80ComReticenciasEIntervalosCorretos() async throws {
        let text = String(repeating: "palavra ", count: 30) + "ação final " + String(repeating: "outra ", count: 30)
        let hit = try #require(
            await index([card(boardA, "Nota", fields: [.text: text])]).search(SearchQuery(parsing: "acao")).groups.first?.hits.first)
        #expect(hit.field == .text)
        let snippet = try #require(hit.snippet)
        #expect(snippet.text.hasPrefix("…"))
        #expect(snippet.text.hasSuffix("…"))
        #expect(snippet.text.count <= 82)
        #expect(snippet.matches.map { String(snippet.text[$0]) } == ["ação"])
    }

    @Test func trechoComVariasOcorrenciasRealcaTodasNaJanela() async throws {
        let results = await index([card(boardA, "Nota", fields: [.text: "gato e gato"])]).search(SearchQuery(parsing: "gato"))
        let hit = try #require(results.groups.first?.hits.first)
        let snippet = try #require(hit.snippet)
        #expect(snippet.text == "gato e gato")
        #expect(snippet.matches.count == 2)
    }

    @Test func realceDoTituloCobreAOcorrencia() async throws {
        let hit = try #require(
            await index([card(boardA, "Meu Ação grande")]).search(SearchQuery(parsing: "acao")).groups.first?.hits.first)
        #expect(hit.titleMatches.map { String(hit.document.title[$0]) } == ["Ação"])
        #expect(hit.field == nil)
    }

    @Test func consultaSoDeFiltrosDevolveTudoQuePassa() async {
        let docs = [card(boardA, "Um", tags: ["x"]), card(boardA, "Dois", tags: ["x"]), card(boardA, "Três")]
        #expect(await titles(docs, "tag:x").count == 2)
    }

    @Test("boardIDs(matching:) ignora o corte de resultados")
    func boardIDsIgnoreLimit() async {
        var documents = (0..<5).map { card(boardA, "cadeira \($0)") }
        documents.append(card(boardB, "cadeira azul", at: old))
        let built = await index(documents)
        let limited = await built.search(SearchQuery(parsing: "cadeira"), limit: 2)
        #expect(limited.isTruncated)
        let ids = await built.boardIDs(matching: SearchQuery(parsing: "cadeira"))
        #expect(ids == [boardA, boardB])
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "")).isEmpty)
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "mesa")).isEmpty)
    }
}
