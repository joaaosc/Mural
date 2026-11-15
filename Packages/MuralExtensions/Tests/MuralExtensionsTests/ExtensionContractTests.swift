import Foundation
import Testing

@testable import MuralExtensions

@Suite("Contador de palavras")
struct WordCounterTests {
    @Test("Conta em minúsculas e ignora palavras de uma letra")
    func countsLowercasedIgnoringSingleLetters() throws {
        var counter = WordCounter()
        try counter.append(["Mural MURAL mural, e a Nuvem"])
        #expect(counter.result() == [WeightedWord(word: "mural", weight: 3), WeightedWord(word: "nuvem", weight: 1)])
    }

    @Test("Ordena por peso e, no empate, em ordem alfabética")
    func ordersByWeightThenAlphabetically() throws {
        var counter = WordCounter()
        try counter.append(["zz bb bb aa aa cc"])
        #expect(counter.result().map(\.word) == ["aa", "bb", "cc", "zz"])
    }

    @Test("Devolve no máximo 200 palavras, as mais pesadas primeiro")
    func cutsAt200() throws {
        var counter = WordCounter()
        try counter.append([(0..<250).map { "palavra\($0)" }.joined(separator: " "), "destaque destaque"])
        let result = counter.result()
        #expect(result.count == 200)
        #expect(result.first == WeightedWord(word: "destaque", weight: 2))
    }

    @Test("Mais de 20 000 palavras distintas num lote é recusado")
    func vocabularyLimitInOneBatch() {
        var counter = WordCounter()
        #expect(throws: WordCounter.Failure.vocabularyLimit) {
            try counter.append([(0...20_000).map { "w\($0)" }.joined(separator: " ")])
        }
    }

    @Test("O teto de vocabulário vale também somando lotes")
    func vocabularyLimitAcrossBatches() throws {
        var counter = WordCounter()
        try counter.append([(0..<20_000).map { "w\($0)" }.joined(separator: " ")])
        try counter.append(["w0 w1"])
        #expect(throws: WordCounter.Failure.vocabularyLimit) { try counter.append(["novidade"]) }
    }
}

@Suite("Limites do contrato")
struct ExtensionValidationLimitTests {
    private func command(_ id: String) -> ExtensionCommand {
        ExtensionCommand(id: id, title: "Comando", symbol: "cloud", zones: [.menu], capabilities: [.board])
    }

    @Test("Até 32 comandos, sem ids repetidos")
    func commandLimits() {
        #expect(ExtensionValidation.commands((0..<32).map { command("c\($0)") }))
        #expect(!ExtensionValidation.commands((0..<33).map { command("c\($0)") }))
        #expect(!ExtensionValidation.commands([command("igual"), command("outro"), command("igual")]))
        #expect(!ExtensionValidation.commands([command("")]))
    }

    @Test("Comando sem zona ou sem capacidade é recusado")
    func commandWithoutZoneOrCapability() {
        #expect(!ExtensionValidation.commands([ExtensionCommand(id: "a", title: "A", symbol: "cloud", zones: [], capabilities: [.board])]))
        #expect(!ExtensionValidation.commands([ExtensionCommand(id: "a", title: "A", symbol: "cloud", zones: [.menu], capabilities: [])]))
    }

    @Test("Peso entre 1 e 1 000 000, palavra única e no máximo 200 palavras")
    func wordLimits() {
        #expect(ExtensionValidation.words([WeightedWord(word: "mural", weight: 1_000_000)]))
        #expect(!ExtensionValidation.words([WeightedWord(word: "mural", weight: 1_000_001)]))
        #expect(!ExtensionValidation.words([WeightedWord(word: "mural", weight: -1)]))
        #expect(!ExtensionValidation.words([WeightedWord(word: "mural", weight: 2), WeightedWord(word: "mural", weight: 1)]))
        #expect(ExtensionValidation.words((0..<200).map { WeightedWord(word: "p\($0)", weight: 1) }))
        #expect(!ExtensionValidation.words((0..<201).map { WeightedWord(word: "p\($0)", weight: 1) }))
    }
}

@Suite("Texto exibível vindo da extensão")
struct ExtensionDisplayTextTests {
    @Test("Caractere de formato ou bidirecional é recusado no título e na palavra")
    func rejectsFormatCharacters() {
        let reversed = "Nuvem\u{202E}sarvalap"
        let command = ExtensionCommand(id: "a", title: reversed, symbol: "cloud", zones: [.menu], capabilities: [.board])
        #expect(!ExtensionValidation.commands([command]))
        #expect(!ExtensionValidation.words([WeightedWord(word: "pala\u{200B}vra", weight: 1)]))
        #expect(ExtensionValidation.words([WeightedWord(word: "palavra", weight: 1)]))
    }

    @Test("Zonas e capacidades sem repetição e no máximo as que existem")
    func capsZonesAndCapabilities() {
        func command(zones: [ExtensionZone], capabilities: [ExtensionCapability]) -> [ExtensionCommand] {
            [ExtensionCommand(id: "a", title: "A", symbol: "cloud", zones: zones, capabilities: capabilities)]
        }
        #expect(ExtensionValidation.commands(command(zones: ExtensionZone.allCases, capabilities: ExtensionCapability.allCases)))
        #expect(!ExtensionValidation.commands(command(zones: [.menu, .menu], capabilities: [.board])))
        #expect(!ExtensionValidation.commands(command(zones: [.menu], capabilities: [.board, .board])))
    }

    @Test("Mensagem de erro passa pelo mesmo filtro antes de aparecer")
    func filtersErrorMessage() {
        #expect(ExtensionValidation.message("Texto grande demais."))
        #expect(!ExtensionValidation.message("Falhou\n\u{202E}"))
        #expect(!ExtensionValidation.message(""))
        #expect(!ExtensionValidation.message(String(repeating: "a", count: 1_025)))
    }
}

@Suite("Ida e volta do pedido e da resposta")
struct ExtensionCodingTests {
    @Test("Pedido codificado e decodificado mantém todos os campos")
    func requestRoundTrip() throws {
        let request = ExtensionRequest(action: .append, runID: UUID(), commandID: "wordcloud", texts: ["mural", "nuvem"])
        let decoded = try JSONDecoder().decode(ExtensionRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded.action == request.action)
        #expect(decoded.version == 1)
        #expect(decoded.runID == request.runID)
        #expect(decoded.commandID == request.commandID)
        #expect(decoded.texts == request.texts)
    }

    @Test("Resposta codificada e decodificada mantém todos os campos")
    func responseRoundTrip() throws {
        let response = ExtensionResponse(
            runID: UUID(),
            commands: [
                ExtensionCommand(
                    id: "wordcloud", title: "Nuvem", symbol: "cloud", zones: [.sidebar, .menubar],
                    capabilities: [.selection, .library])
            ],
            words: [WeightedWord(word: "mural", weight: 2)], note: "nota", error: "falha")
        let decoded = try JSONDecoder().decode(ExtensionResponse.self, from: JSONEncoder().encode(response))
        #expect(decoded.version == 1)
        #expect(decoded.runID == response.runID)
        #expect(decoded.commands == response.commands)
        #expect(decoded.words == response.words)
        #expect(decoded.note == "nota")
        #expect(decoded.error == "falha")
    }
}
