import MuralKit
import Testing

@testable import MuralSearch

struct SearchQueryTests {
    typealias Term = SearchQuery.Term

    private func terms(_ text: String) -> [Term] { SearchQuery(parsing: text).terms }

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
            ("nota", .card(.text)), ("postit", .card(.sticky)), ("post-it", .card(.sticky)), ("lista", .card(.checklist)),
            ("lembrete", .card(.reminder)), ("foto", .card(.image)), ("imagem", .card(.image)), ("image", .card(.image)),
            ("vídeo", .card(.video)), ("video", .card(.video)), ("pdf", .card(.pdf)), ("link", .card(.link)),
            ("música", .card(.music)), ("musica", .card(.music)), ("music", .card(.music)), ("contato", .card(.contact)),
            ("contact", .card(.contact)), ("pasta", .card(.folder)), ("folder", .card(.folder)), ("texto", .freeText),
            ("text", .freeText), ("áudio", .card(.audio)), ("audio", .card(.audio)), ("arquivo", .card(.fileReference)),
            ("file", .card(.fileReference)), ("app", .card(.appLink)),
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
}
