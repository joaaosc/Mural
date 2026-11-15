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
