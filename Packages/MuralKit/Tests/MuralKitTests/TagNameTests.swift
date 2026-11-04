import Foundation
import Testing

@testable import MuralKit

@Suite("Nomes de etiqueta")
struct TagNameTests {
    @Test("Apara, deixa um espaço só entre as palavras e tira o # do começo")
    func cleansEachName() {
        #expect(TagName.normalize(["  Viagem  "]) == ["Viagem"])
        #expect(TagName.normalize(["Cliente \t  001\n"]) == ["Cliente 001"])
        #expect(TagName.normalize(["#viagem", "## praia", "C#"]) == ["viagem", "praia", "C#"], "só o # do começo sai")
    }

    @Test("Vazias saem, inclusive as que só tinham espaços ou #")
    func dropsEmptyNames() {
        #expect(TagName.normalize(["", "   ", "#", " # ", "Casa"]) == ["Casa"])
        #expect(TagName.normalize([]).isEmpty)
    }

    @Test("Repetidas que só diferem em maiúsculas, acentos ou largura saem; fica a primeira grafia")
    func dropsRepeatedNames() {
        #expect(TagName.normalize(["Viágem", "viagem", "VIAGEM", " #Viagem", "Praia"]) == ["Viágem", "Praia"])
        #expect(TagName.normalize(["ＡＢＣ", "abc"]) == ["ＡＢＣ"], "largura cheia e comum são a mesma etiqueta")
    }

    @Test("Cada etiqueta fica com no máximo 50 caracteres, sem espaço no fim depois do corte")
    func cutsLongNames() {
        let long = String(repeating: "a", count: 80)
        #expect(TagName.normalize([long]) == [String(repeating: "a", count: TagName.maximumLength)])
        let breaksAtSpace = String(repeating: "b", count: 49) + " resto"
        #expect(TagName.normalize([breaksAtSpace]) == [String(repeating: "b", count: 49)])
        let emoji = String(repeating: "👩‍👩‍👧", count: 60)
        #expect(TagName.normalize([emoji]).first?.count == TagName.maximumLength, "conta caracteres, não bytes")
    }

    @Test("Ficam as 20 primeiras etiquetas; as repetidas não ocupam lugar")
    func keepsTheFirstTwenty() {
        let names = (1...25).map { "Etiqueta \($0)" }
        #expect(TagName.normalize(names) == Array(names.prefix(TagName.maximumCount)))
        #expect(TagName.normalize(["Casa", "casa"] + names).count == TagName.maximumCount)
        #expect(TagName.normalize(["Casa", "casa"] + names).first == "Casa")
    }

    @Test("Normalizar de novo não muda nada")
    func isIdempotent() {
        let once = TagName.normalize(["  #Viagem ", "praia  azul", String(repeating: "x", count: 70), "PRAIA azul"])
        #expect(TagName.normalize(once) == once)
    }

    @Test("A chave ignora maiúsculas, acentos e largura, e diferencia nomes diferentes")
    func keyComparesNames() {
        #expect(TagName.key("Viágem") == TagName.key("VIAGEM"))
        #expect(TagName.key("Ｖｉａｇｅｍ") == TagName.key("viagem"))
        #expect(TagName.key("Viagem") != TagName.key("Viagens"))
    }
}
