import Testing

@testable import Mural

/// A dica do mural vazio só ensina a colar e a usar a barra de criar quando dá para pôr conteúdo; senão diz o motivo.
@Suite("Dica do mural vazio")
@MainActor
struct EmptyBoardHintTests {
    @Test("Mural editável ensina a pôr conteúdo")
    func editableTeaches() {
        let message = RootView.emptyBoardMessage(acceptsNewContent: true, isAwaitingCloud: false, isReadOnly: false)
        #expect(message?.contains("⌘V") == true)
    }

    @Test("Mural que só se vê diz que é somente leitura, sem ensinar o que não dá")
    func readOnlySaysWhy() {
        #expect(RootView.emptyBoardMessage(acceptsNewContent: false, isAwaitingCloud: false, isReadOnly: true) == "Somente leitura")
    }

    @Test("Mural ainda baixando do iCloud diz que está baixando")
    func downloadingSaysWhy() {
        #expect(
            RootView.emptyBoardMessage(acceptsNewContent: false, isAwaitingCloud: true, isReadOnly: true) == "Baixando do iCloud…")
    }
}
