import MuralKit
import Testing

@testable import MuralSearch

struct SearchQueryTests {
    typealias Term = SearchQuery.Term

    private func terms(_ text: String) -> [Term] { SearchQuery(parsing: text).terms }
    private func sides(_ text: String) -> [[Term]] { SearchQuery(parsing: text).alternatives }

    @Test func palavrasSaoNormalizadas() {
        #expect(terms("  Ação  VIAGEM ") == [.word("acao"), .word("viagem")])
    }

    @Test func fraseEntreAspas() {
        #expect(terms("\"Em Andamento\" casa") == [.phrase("em andamento"), .word("casa")])
    }

    @Test func aspasSemFecharVaoAteOFim() {
        #expect(terms("foo \"bar baz") == [.word("foo"), .phrase("bar baz")])
    }

    @Test func exclusaoDePalavraEDeFrase() {
        #expect(terms("-Rascunho -\"ideia velha\"") == [.excluded("rascunho"), .excluded("ideia velha")])
    }

    @Test(arguments: ["tag", "etiqueta"]) func operadorDeEtiqueta(_ name: String) {
        #expect(terms("\(name):Viagem") == [.tag("viagem")])
    }

    @Test(arguments: ["mural", "board"]) func operadorDeMural(_ name: String) {
        #expect(terms("\(name):Casa") == [.board("casa")])
    }

    @Test(arguments: ["pasta", "folder"]) func operadorDePasta(_ name: String) {
        #expect(terms("\(name):Fotos") == [.folder("fotos")])
    }

    @Test(arguments: ["tipo", "type"]) func operadorDeTipo(_ name: String) {
        let expected: [(String, SearchQuery.KindFilter)] = [
            ("nota", .card(.text)), ("note", .card(.text)), ("postit", .card(.sticky)), ("post-it", .card(.sticky)),
            ("adesiva", .card(.sticky)), ("adesivas", .card(.sticky)), ("\"nota adesiva\"", .card(.sticky)),
            ("\"notas adesivas\"", .card(.sticky)), ("sticky", .card(.sticky)), ("\"sticky note\"", .card(.sticky)),
            ("lista", .card(.checklist)),
            ("lembrete", .card(.reminder)), ("foto", .card(.image)), ("imagem", .card(.image)), ("image", .card(.image)),
            ("vídeo", .card(.video)), ("video", .card(.video)), ("pdf", .card(.pdf)), ("link", .card(.link)),
            ("música", .card(.music)), ("musica", .card(.music)), ("music", .card(.music)), ("contato", .card(.contact)),
            ("contact", .card(.contact)), ("pasta", .card(.folder)), ("folder", .card(.folder)), ("texto", .freeText),
            ("text", .freeText), ("áudio", .card(.audio)), ("audio", .card(.audio)), ("arquivo", .card(.fileReference)),
            ("file", .card(.fileReference)), ("app", .card(.appLink)), ("livro", .card(.book)), ("book", .card(.book)),
        ]
        for (value, filter) in expected {
            #expect(terms("\(name):\(value)") == [.kind(filter)], "\(name):\(value)")
        }
    }

    @Test(arguments: ["cor", "color"]) func operadorDeCor(_ name: String) {
        let expected: [(String, TagColor)] = [
            ("vermelho", .red), ("red", .red), ("laranja", .orange), ("orange", .orange), ("amarelo", .yellow),
            ("yellow", .yellow), ("verde", .green), ("green", .green), ("azul", .blue), ("blue", .blue),
            ("roxo", .purple), ("purple", .purple), ("cinza", .gray), ("gray", .gray),
        ]
        for (value, color) in expected {
            #expect(terms("\(name):\(value)") == [.color(color)], "\(name):\(value)")
        }
    }

    @Test func valorEntreAspas() {
        #expect(terms("tag:\"Em Andamento\" x") == [.tag("em andamento"), .word("x")])
    }

    @Test func nomeEValorSemDiferenciarMaiusculas() {
        #expect(terms("TIPO:Nota") == [.kind(.card(.text))])
        #expect(terms("Etiqueta:AÇÃO") == [.tag("acao")])
    }

    @Test func vazioOuEspacos() {
        #expect(SearchQuery(parsing: "").isEmpty)
        #expect(SearchQuery(parsing: "   \n ").isEmpty)
    }

    @Test func operadorSemValorEIgnorado() {
        #expect(terms("tag:") == [])
        #expect(terms("tag: casa") == [.word("casa")])
    }

    @Test func valorInvalidoOuOperadorDesconhecidoViraPalavra() {
        #expect(terms("tipo:xyz") == [.word("tipo:xyz")])
        #expect(terms("cor:xyz") == [.word("cor:xyz")])
        #expect(terms("foo:bar") == [.word("foo:bar")])
    }

    // MARK: OU

    @Test(arguments: ["OU", "OR", "|"]) func ouSeparaOsLadosEOEPrendeMais(_ separator: String) {
        #expect(sides("casa jardim \(separator) quintal") == [[.word("casa"), .word("jardim")], [.word("quintal")]])
        #expect(sides("a \(separator) b \(separator) c") == [[.word("a")], [.word("b")], [.word("c")]])
    }

    @Test func barraColadaTambemSepara() {
        #expect(sides("casa|quintal") == [[.word("casa")], [.word("quintal")]])
        #expect(sides("casa |quintal") == [[.word("casa")], [.word("quintal")]])
        #expect(sides("tag:a|tag:b") == [[.tag("a")], [.tag("b")]])
    }

    @Test func ouEmMinusculoContinuaPalavraComum() {
        #expect(sides("casa ou quintal") == [[.word("casa"), .word("ou"), .word("quintal")]])
        #expect(sides("casa or quintal") == [[.word("casa"), .word("or"), .word("quintal")]])
        #expect(sides("casa Ou quintal") == [[.word("casa"), .word("ou"), .word("quintal")]])
    }

    @Test func ouNoComecoNoFimOuRepetidoViraPalavra() {
        #expect(sides("OU casa") == [[.word("ou"), .word("casa")]])
        #expect(sides("casa OU") == [[.word("casa"), .word("ou")]])
        #expect(sides("OU") == [[.word("ou")]])
        #expect(sides("casa OU OU quintal") == [[.word("casa"), .word("ou"), .word("ou"), .word("quintal")]])
        #expect(sides("casa || quintal") == [[.word("casa"), .word("|"), .word("|"), .word("quintal")]])
        #expect(sides("|") == [[.word("|")]])
        // Um OU válido continua separando mesmo que outro, no fim, vire palavra.
        #expect(sides("a OU b OU") == [[.word("a")], [.word("b"), .word("ou")]])
    }

    @Test func ouDentroDeAspasNaoSepara() {
        #expect(sides("\"casa OU quintal\"") == [[.phrase("casa ou quintal")]])
        #expect(sides("\"casa|quintal\"") == [[.phrase("casa|quintal")]])
        #expect(sides("tag:\"a OU b\"") == [[.tag("a ou b")]])
        #expect(sides("-\"a OU b\"") == [[.excluded("a ou b")]])
    }

    @Test func exclusaoEOperadoresValemEmCadaLado() {
        #expect(
            sides("casa -rascunho OU tag:viagem cor:azul")
                == [[.word("casa"), .excluded("rascunho")], [.tag("viagem"), .color(.blue)]])
        #expect(sides("-a OU -b") == [[.excluded("a")], [.excluded("b")]])
    }

    @Test func ladoSemTermoSome() {
        #expect(sides("casa OU tag:") == [[.word("casa")]])
        #expect(sides("tag: OU casa") == [[.word("casa")]])
        #expect(SearchQuery(parsing: "tag: OU cor:").isEmpty)
    }

    @Test func termsJuntaOsLadosNaOrdemEscrita() {
        #expect(terms("a b OU c") == [.word("a"), .word("b"), .word("c")])
        #expect(!SearchQuery(parsing: "a OU b").isEmpty)
    }

    // MARK: Escopo por campo

    @Test func escopoPorCampo() {
        let expected: [(String, SearchField)] = [
            ("título", .title), ("titulo", .title), ("title", .title), ("texto", .text), ("text", .text),
            ("legenda", .caption), ("caption", .caption), ("link", .link),
        ]
        for (name, field) in expected {
            #expect(terms("\(name):Casa") == [.field(field, "casa")], "\(name):Casa")
        }
    }

    @Test func nomeDoCampoSemDiferenciarMaiusculasEAcentos() {
        #expect(terms("TÍTULO:Casa") == [.field(.title, "casa")])
        #expect(terms("Legenda:AÇÃO") == [.field(.caption, "acao")])
    }

    @Test func campoComFraseEntreAspas() {
        #expect(terms("título:\"Casa Grande\" x") == [.field(.title, "casa grande"), .word("x")])
    }

    @Test func campoSemValorEIgnoradoELinkAceitaEndereco() {
        #expect(terms("título:") == [])
        #expect(terms("título: casa") == [.word("casa")])
        #expect(terms("link:https://example.com/a") == [.field(.link, "https://example.com/a")])
    }

    @Test func campoNegadoContinuaExclusaoDePalavra() {
        // Antes de existir escopo por campo, "-título:casa" era a exclusão do texto "titulo:casa"; segue assim.
        #expect(terms("-título:casa") == [.excluded("titulo:casa")])
    }

    @Test func campoDentroDoOu() {
        #expect(sides("título:casa OU texto:jardim") == [[.field(.title, "casa")], [.field(.text, "jardim")]])
    }

    // MARK: Filtros de conteúdo

    @Test(arguments: ["tem", "has"]) func temFiltraPorConteudo(_ name: String) {
        let expected: [(String, SearchQuery.ContentFilter)] = [
            ("anexo", .attachment), ("attachment", .attachment), ("link", .link), ("etiqueta", .tag), ("tag", .tag),
            ("legenda", .caption), ("caption", .caption), ("tarefa", .task), ("task", .task), ("destaque", .highlight),
            ("highlight", .highlight),
        ]
        for (value, filter) in expected {
            #expect(terms("\(name):\(value)") == [.has(filter)], "\(name):\(value)")
        }
    }

    @Test(arguments: ["tarefa", "task"]) func tarefaPedeEstado(_ name: String) {
        let expected: [(String, SearchQuery.ContentFilter)] = [
            ("aberta", .openTask), ("open", .openTask), ("feita", .doneTask), ("done", .doneTask),
        ]
        for (value, filter) in expected {
            #expect(terms("\(name):\(value)") == [.has(filter)], "\(name):\(value)")
        }
    }

    @Test func filtroDeConteudoComValorDesconhecidoViraPalavra() {
        #expect(terms("tem:xyz") == [.word("tem:xyz")])
        #expect(terms("tarefa:xyz") == [.word("tarefa:xyz")])
        // "tarefa" é valor de tem:, mas não de tarefa:.
        #expect(terms("tarefa:tarefa") == [.word("tarefa:tarefa")])
        #expect(terms("tem:aberta") == [.word("tem:aberta")])
    }

    @Test func filtroDeConteudoSemValorEIgnorado() {
        #expect(terms("tem:") == [])
        #expect(terms("tarefa: casa") == [.word("casa")])
    }

    @Test func filtroDeConteudoSemDiferenciarMaiusculasEAcentos() {
        #expect(terms("TEM:Tarefa") == [.has(.task)])
        #expect(terms("Tarefa:ABERTA") == [.has(.openTask)])
        #expect(terms("tem:\"Etiqueta\" x") == [.has(.tag), .word("x")])
    }

    @Test func filtroDeConteudoDentroDoOu() {
        #expect(sides("tem:anexo OU tarefa:aberta -rascunho") == [[.has(.attachment)], [.has(.openTask), .excluded("rascunho")]])
    }
}
