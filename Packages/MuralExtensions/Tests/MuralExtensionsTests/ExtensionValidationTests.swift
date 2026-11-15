import Testing

@testable import MuralExtensions

@Test func validatesUntrustedResults() {
    #expect(ExtensionValidation.words([WeightedWord(word: "Mural", weight: 1)]))
    #expect(!ExtensionValidation.words([WeightedWord(word: " ", weight: 1)]))
    #expect(!ExtensionValidation.words([WeightedWord(word: "Mural", weight: 0)]))
    let command = ExtensionCommand(
        id: "cloud", title: "Nuvem", symbol: "cloud", zones: [.menu], capabilities: [.selection])
    #expect(ExtensionValidation.commands([command]))
    #expect(!ExtensionValidation.commands([command, command]))
}

private func command(title: String = "Nuvem", symbol: String = "cloud") -> ExtensionCommand {
    ExtensionCommand(id: "cloud", title: title, symbol: symbol, zones: [.menu], capabilities: [.selection])
}

@Test("Símbolo vindo da extensão só aceita minúsculas, dígitos e pontos, até 64 caracteres")
func rejectsUntrustedSymbols() {
    #expect(ExtensionValidation.commands([command(symbol: "text.word.spacing")]))
    #expect(ExtensionValidation.commands([command(symbol: String(repeating: "a", count: 64))]))
    for symbol in ["Cloud", "cloud fill", "cloud/../x", "nuvem-1", "nuvém", String(repeating: "a", count: 65)] {
        #expect(!ExtensionValidation.commands([command(symbol: symbol)]), "\(symbol)")
    }
}

@Test("Título vindo da extensão não aceita quebra de linha nem caracteres de controle")
func rejectsControlCharactersInTitle() {
    #expect(ExtensionValidation.commands([command(title: "Nuvem de Palavras")]))
    for title in ["Nuvem\nde Palavras", "Nuvem\rde", "Nuvem\u{2028}de", "Nuvem\u{7}", "Nuvem\u{0}", "\tNuvem"] {
        #expect(!ExtensionValidation.commands([command(title: title)]), "\(title.debugDescription)")
    }
}

@Test func countsWordsAcrossBatches() throws {
    var counter = WordCounter()
    try counter.append(["Mural, mural e jardim"])
    try counter.append(["Jardim azul"])
    #expect(
        counter.result() == [
            WeightedWord(word: "jardim", weight: 2), WeightedWord(word: "mural", weight: 2),
            WeightedWord(word: "azul", weight: 1),
        ])
}
