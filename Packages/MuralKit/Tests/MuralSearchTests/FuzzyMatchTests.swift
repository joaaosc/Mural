import Testing

@testable import MuralSearch

struct FuzzyMatchTests {
    /// Os textos de `titles` que casam com `query`, do melhor para o pior.
    private func ranked(_ titles: [String], _ query: String, limit: Int = 50) -> [String] {
        FuzzyMatch.rank(titles.map(FuzzyMatch.Candidate.init), query: .init(query), limit: limit).map { titles[$0.index] }
    }

    @Test func precisaSerSubsequenciaNaMesmaOrdem() {
        #expect(FuzzyMatch.match("nm", in: "Novo Mural") != nil)
        #expect(FuzzyMatch.match("mn", in: "Novo Mural") == nil)
        #expect(FuzzyMatch.match("xyz", in: "Novo Mural") == nil)
        // A mesma letra não casa duas vezes.
        #expect(FuzzyMatch.match("nn", in: "Novo Mural") == nil)
        #expect(FuzzyMatch.match("nn", in: "Nonno") != nil)
    }

    @Test func posicoesApontamParaOsCaracteresDoTextoOriginal() throws {
        let match = try #require(FuzzyMatch.match("nm", in: "Novo Mural"))
        #expect(match.positions == [0, 5])
        // O realce usa a posição do original, também com acento e maiúscula.
        let accented = try #require(FuzzyMatch.match("acao", in: "Ação"))
        #expect(accented.positions == [0, 1, 2, 3])
    }

    @Test func maiusculasEAcentosNaoImportam() {
        #expect(FuzzyMatch.match("ACAO", in: "ação de graças") != nil)
        #expect(FuzzyMatch.match("graca", in: "Ação de GRAÇAS") != nil)
        #expect(FuzzyMatch.match("ação", in: "ACAO") != nil)
    }

    @Test func comecoDePalavraGanhaDeLetraNoMeioDaPalavra() {
        // "nm": N e M abrem palavra em "Novo Mural"; em "Anime" caem no meio.
        #expect(ranked(["Anime", "Nome", "Novo Mural"], "nm") == ["Novo Mural", "Nome", "Anime"])
        #expect(ranked(["Renovar contrato", "Novo mural", "Lanova"], "nov").first == "Novo mural")
    }

    @Test func letrasSeguidasGanhamDeLetrasEspalhadas() {
        #expect(ranked(["c a s a", "casa"], "casa") == ["casa", "c a s a"])
        #expect(ranked(["Compras da semana", "Casa"], "casa").first == "Casa")
    }

    @Test func textoIgualEPrefixoGanhamDoMaisLongo() {
        #expect(ranked(["Mural de viagem", "Mural"], "mural") == ["Mural", "Mural de viagem"])
        #expect(ranked(["Meu mural", "Mural de viagem"], "mural").first == "Mural de viagem")
    }

    @Test func palavrasDaConsultaCasamEmQualquerOrdemETodasSaoExigidas() {
        #expect(ranked(["Novo Mural", "Mural antigo"], "mural novo") == ["Novo Mural"])
        #expect(ranked(["Novo Mural"], "novo xyz").isEmpty)
        let match = FuzzyMatch.match("mural novo", in: "Novo Mural")
        #expect(match?.positions == [0, 1, 2, 3, 5, 6, 7, 8, 9])
    }

    @Test func notaIgualMantemAOrdemDaLista() {
        #expect(ranked(["Ab", "Ac", "Ad"], "a") == ["Ab", "Ac", "Ad"])
        #expect(ranked(["Ad", "Ac", "Ab"], "a") == ["Ad", "Ac", "Ab"])
    }

    @Test func consultaVaziaDevolveOsPrimeirosNaOrdemOriginal() {
        #expect(ranked(["c", "a", "b"], "", limit: 2) == ["c", "a"])
        #expect(ranked(["c", "a", "b"], "   ", limit: 10) == ["c", "a", "b"])
        #expect(FuzzyMatch.rank(["a"].map(FuzzyMatch.Candidate.init), query: .init(""), limit: 1).first?.match.positions == [])
        #expect(ranked(["a"], "a", limit: 0).isEmpty)
    }

    @Test func limiteCortaDepoisDeOrdenar() {
        let titles = (0..<10).map { "mural \($0)" } + ["mural"]
        #expect(ranked(titles, "mural", limit: 3).first == "mural")
        #expect(ranked(titles, "mural", limit: 3).count == 3)
    }

    @Test func tetosDeTamanho() {
        // Consulta maior que o teto não casa; texto longo só vale até o teto de caracteres.
        #expect(
            FuzzyMatch.match(String(repeating: "a", count: FuzzyMatch.maximumQueryLength + 1), in: String(repeating: "a", count: 300))
                == nil)
        let late = String(repeating: "a", count: FuzzyMatch.maximumCandidateLength) + "zebra"
        #expect(FuzzyMatch.match("zebra", in: late) == nil)
        #expect(FuzzyMatch.match("aaa", in: late) != nil)
    }

    @Test func maiusculaAposMinusculaAbrePalavra() throws {
        let camel = try #require(FuzzyMatch.match("nm", in: "novoMural"))
        let flat = try #require(FuzzyMatch.match("nm", in: "novomural"))
        #expect(camel.score > flat.score)
    }
}
