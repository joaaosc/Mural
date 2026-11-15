import MuralExtensions
import Testing

@testable import Mural

@Suite("Símbolo dos comandos de extensão")
@MainActor
struct MuralExtensionSymbolTests {
    private func command(symbol: String) -> ExtensionCommand {
        ExtensionCommand(id: "teste", title: "Teste", symbol: symbol, zones: [.menu], capabilities: [.selection])
    }

    @Test("Símbolo que existe no sistema é usado como veio")
    func existingSymbol() {
        #expect(command(symbol: "text.word.spacing").displaySymbol == "text.word.spacing")
    }

    @Test("Nome bem formado que não existe no sistema cai no ícone genérico de extensão")
    func missingSymbol() {
        #expect(command(symbol: "simbolo.que.nao.existe").displaySymbol == "puzzlepiece.extension")
    }
}
