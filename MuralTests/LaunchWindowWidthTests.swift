import Foundation
import Testing

@testable import Mural

/// A largura da janela no modo de teste nunca vem de um quadro guardado: sem o argumento, os testes de interface ganham 1 240 pt.
@Suite("Largura da janela nos testes de interface")
@MainActor
struct LaunchWindowWidthTests {
    @Test("Com -uiTesting ou -uiTestingKeep e sem o argumento de largura, a janela abre com 1 240 pt")
    func defaultsToTheStandardWidth() {
        #expect(LaunchConfiguration.testWindowWidth(arguments: ["-uiTesting"]) == 1_240)
        #expect(LaunchConfiguration.testWindowWidth(arguments: ["-uiTestingKeep"]) == 1_240)
    }

    @Test("O argumento de largura vale sobre o padrão")
    func explicitWidthWins() {
        #expect(LaunchConfiguration.testWindowWidth(arguments: ["-uiTestingWindowWidth", "600", "-uiTesting"]) == 600)
    }

    @Test("Só com -manualTesting, ou fora do modo de teste, a largura não é imposta")
    func otherwiseNil() {
        #expect(LaunchConfiguration.testWindowWidth(arguments: ["-manualTesting"]) == nil)
        #expect(LaunchConfiguration.testWindowWidth(arguments: []) == nil)
    }

    @Test("A janela volta como estava fora dos testes; nos testes, só com -uiTestingRestoresWindows; nunca com -manualTesting")
    func restoresWindowsOnlyWhereAllowed() {
        #expect(LaunchConfiguration.restoresWindows(arguments: []))
        #expect(!LaunchConfiguration.restoresWindows(arguments: ["-uiTesting"]))
        #expect(!LaunchConfiguration.restoresWindows(arguments: ["-uiTestingKeep"]))
        #expect(LaunchConfiguration.restoresWindows(arguments: ["-uiTestingKeep", "-uiTestingRestoresWindows"]))
        #expect(!LaunchConfiguration.restoresWindows(arguments: ["-manualTesting"]))
        #expect(!LaunchConfiguration.restoresWindows(arguments: ["-manualTesting", "-uiTestingRestoresWindows"]))
    }
}
