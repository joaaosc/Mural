import Foundation
import MuralKit
import Testing

@testable import Mural

/// A aba Desenhar da barra lateral: o que ela mostra, os textos de instrução e do aviso e o que cada item do seletor de ferramenta representa.
@Suite("Painel de desenho")
@MainActor
struct InkToolsPanelTests {
    @Test("O painel omite a instrução de teclas de desenho desativadas")
    func instructionWithoutLetterShortcuts() {
        #expect(InkWording.instruction(for: nil, letterShortcutsEnabled: false) == "Escolha uma ferramenta abaixo.")
    }

    @Test("A aba Desenhar mostra as ferramentas só com mural aberto, fora da galeria e onde se pode desenhar")
    func availability() {
        #expect(InkPanelAvailability(hasSelectedTab: true, showsGallery: false, canDraw: true) == .ready)
        #expect(InkPanelAvailability(hasSelectedTab: false, showsGallery: false, canDraw: false) == .noBoard)
        #expect(InkPanelAvailability(hasSelectedTab: true, showsGallery: true, canDraw: true) == .noBoard)
        #expect(InkPanelAvailability(hasSelectedTab: true, showsGallery: false, canDraw: false) == .unavailable)
        #expect(InkPanelAvailability.noBoard.message == "Abra um mural para desenhar")
        #expect(InkPanelAvailability.unavailable.message == "O desenho fica no mural, fora de pastas e páginas.")
        #expect(InkPanelAvailability.ready.message == nil)
    }

    @Test("A instrução muda com a ferramenta e diz para manter o botão pressionado")
    func instructionFollowsTheMode() {
        #expect(InkWording.instruction(for: nil) == "Escolha uma ferramenta abaixo ou tecle P, M, H ou E.")
        #expect(
            InkWording.instruction(for: .draw(.pen))
                == "Mantenha o botão pressionado e arraste no mural. Solte para terminar. "
                + "Depois de cada gesto a ferramenta desliga; Shift ao soltar a mantém. Esc sai.")
        #expect(InkWording.instruction(for: .draw(.highlighter)) == InkWording.instruction(for: .draw(.marker)))
        #expect(InkWording.instruction(for: .shape(.curve)).hasPrefix(InkShapes.Kind.curve.hint))
        #expect(InkWording.instruction(for: .connect).hasPrefix("Arraste de um cartão até outro."))
        #expect(InkWording.instruction(for: .erase).contains("Mantenha o botão pressionado"))
    }

    @Test("O aviso no mural diz a ferramenta e o Shift, e lembra de manter pressionado só nas primeiras vezes")
    func statusHint() {
        #expect(InkWording.statusHint(for: .draw(.pen), showsHowTo: false) == "Lápis · desliga ao soltar · ⇧ mantém")
        #expect(InkWording.statusHint(for: .shape(.curve), showsHowTo: false) == "Curva · desliga ao soltar · ⇧ mantém")
        let howTo = "Lápis · desliga ao soltar · ⇧ mantém · mantenha pressionado e arraste"
        #expect(InkWording.statusHint(for: .draw(.pen), showsHowTo: true) == howTo)
        #expect(InkWording.statusHint(for: .erase, showsHowTo: false) == "Apagador · desliga ao soltar · ⇧ mantém")
        #expect(InkWording.statusHint(for: .connect, showsHowTo: false, pending: "solte sobre outro cartão").hasSuffix("outro cartão"))
    }

    @Test("O lembrete aparece nas 5 primeiras ativações e o contador não passa do limite")
    func howToCounterIsCapped() throws {
        let defaults = try #require(UserDefaults(suiteName: "InkToolsPanelTests.howTo"))
        defaults.removePersistentDomain(forName: "InkToolsPanelTests.howTo")
        let shown = (0..<8).map { _ in InkHowToHint.registerActivation(in: defaults) }
        #expect(shown == [true, true, true, true, true, false, false, false])
        #expect(defaults.integer(forKey: InkHowToHint.defaultsKey) == InkHowToHint.limit)
    }

    @Test("Os ids de acessibilidade do modo Desenhar continuam os de antes")
    func stableIdentifiers() {
        #expect(InkPanelTool.noTool.title == "Cursor" && InkPanelTool.noTool.keyName == "Esc")
        #expect(InkPanelTool.allCases.map(\.keyName) == ["Esc", "P", "M", "H", "E"])
        #expect(InkShapes.Kind.allCases.map { "ink-shape-\($0.rawValue)" }.count == 5)
        #expect(InkWording.connectSummary == "Liga dois cartões com uma seta.")
    }

    @Test("O seletor mostra o modo da caixa de ferramentas")
    func toolFollowsTheToolboxMode() {
        #expect(InkPanelTool(mode: nil) == .noTool)
        #expect(InkPanelTool(mode: .erase) == .eraser)
        #expect(InkPanelTool(mode: .draw(.pen)) == .pen)
        #expect(InkPanelTool(mode: .draw(.marker)) == .marker)
        #expect(InkPanelTool(mode: .draw(.highlighter)) == .highlighter)
        #expect(InkPanelTool.allCases.compactMap(\.inkTool) == InkTool.allCases)
    }

    @Test("Cada ferramenta tem nome, a tecla do menu na dica, símbolo e identificador próprios")
    func toolsCarryTheMenuWording() {
        #expect(InkPanelTool.pen.help == "Lápis (P)")
        #expect(InkPanelTool.marker.help == "Marcador (M)")
        #expect(InkPanelTool.highlighter.help == "Marca-texto (H)")
        #expect(InkPanelTool.eraser.help == "Apagador (E)")
        #expect(InkPanelTool.noTool.help == "Cursor (Esc)")
        #expect(InkPanelTool.eraser.title == InkWording.eraser && InkPanelTool.noTool.title == InkWording.cursor)
        #expect(Set(InkPanelTool.allCases.map(\.systemImage)).count == InkPanelTool.allCases.count)
        #expect(
            InkPanelTool.allCases.map(\.accessibilityIdentifier) == [
                "ink-tool-none", "ink-tool-pen", "ink-tool-marker", "ink-tool-highlighter", "ink-tool-eraser",
            ])
    }

    @Test("O identificador da bolinha é o código da cor sem # e sem a opacidade, em minúsculas")
    func colorIdentifier() {
        #expect(InkColor(red: 0x00, green: 0x7A, blue: 0xFF).panelIdentifier == "ink-color-007aff")
        #expect(InkColor.black.panelIdentifier == "ink-color-000000")
        let identifiers = InkPalette.swatches.map(\.color.panelIdentifier)
        #expect(Set(identifiers).count == InkPalette.swatches.count, "as 12 cores fixas têm identificadores distintos")
    }
}
