import XCTest

/// O painel de desenho da barra lateral, no app de verdade: escolher a ferramenta, desenhar, desfazer, voltar a abrir cartões,
/// trocar a cor e ver o painel desabilitado dentro de uma pasta.
final class InkToolsPanelUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre o rascunho de exemplo pela barra lateral e a deixa aberta: é nela que fica o painel.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // Os pares "-chave valor" vêm antes de "-uiTesting" (depois dele o macOS os leria como valor daquele argumento). O painel
        // começa aberto mesmo que um teste anterior o tenha recolhido.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho deveria abrir no mural")
        app.assertDefaultWindowSize()
        return app
    }

    /// Abre a aba Desenhar da barra lateral: o painel de desenho só existe nela. O segmento do seletor é achado pelo rótulo,
    /// porque os segmentos de um `Picker` segmentado saem com o nome do símbolo como identificador.
    @MainActor
    private func openDrawMode(in app: XCUIApplication) {
        let label = NSPredicate(format: "label == %@", "Desenhar")
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "o seletor da barra lateral tem o segmento Desenhar")
        segment.click()
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func wait(for element: XCUIElement, _ predicate: @escaping (XCUIElement) -> Bool, timeout: TimeInterval = 5) -> Bool {
        let condition = NSPredicate { _, _ in predicate(element) }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)], timeout: timeout) == .completed
    }

    /// O painel de desenho só existe na aba Desenhar: no modo Murais não há, e a instrução do topo muda com a ferramenta.
    @MainActor
    func testDrawPanelOnlyInDrawMode() throws {
        let app = launch()
        XCTAssertFalse(element("ink-panel", in: app).exists, "no modo Murais não há painel de desenho")
        XCTAssertFalse(element("ink-tool-pen", in: app).exists)
        openDrawMode(in: app)
        XCTAssertTrue(element("ink-panel", in: app).waitForExistence(timeout: 5), "no modo Desenhar há")
        let instruction = element("ink-instruction", in: app)
        XCTAssertTrue(instruction.waitForExistence(timeout: 5))
        XCTAssertTrue(instruction.label.contains("Escolha uma ferramenta"), "sem ferramenta: \(instruction.label)")
        element("ink-tool-pen", in: app).click()
        XCTAssertTrue(
            wait(for: instruction) { $0.label.contains("Mantenha o botão pressionado") },
            "com o lápis a instrução manda manter o botão pressionado: \(instruction.label)")
        XCTAssertTrue(element("ink-tool-pen", in: app).isHittable, "as ferramentas continuam achadas dentro do contêiner")
    }

    @MainActor
    func testPanelDrawsUndoesChangesColorAndDisablesInsideFolder() throws {
        let app = launch()
        XCTAssertFalse(element("ink-panel", in: app).exists, "no modo Murais não há painel de desenho")
        openDrawMode(in: app)
        let panel = element("ink-panel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "com um mural aberto, a aba Desenhar mostra o painel")
        let canvas = element("board-canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String ?? "", "", "a fixture começa sem tinta (valor vazio)")
        let clear = element("ink-clear", in: app)
        XCTAssertFalse(clear.isEnabled, "sem tinta não há o que limpar")

        // Lápis pelo painel, e um traço no meio do mural (com a ferramenta ligada os cartões não pegam o arrasto).
        let pen = element("ink-tool-pen", in: app)
        pen.click()
        XCTAssertTrue(wait(for: pen) { $0.isSelected }, "o lápis fica escolhido no painel")
        // Abaixo dos cartões de exemplo e à direita da barra de criar cartões (a barra lateral aberta empurra o mural para a
        // direita). Devagar, com o botão do mouse, para o traço juntar vários pontos.
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.78))
        start.click(
            forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 120, dy: 30)), withVelocity: XCUIGestureVelocity(300),
            thenHoldForDuration: 0.1)
        XCTAssertTrue(wait(for: canvas) { $0.value as? String == "1 traço" }, "o arrasto vira um traço: \(canvas.value ?? "")")
        XCTAssertTrue(wait(for: clear) { $0.isEnabled }, "com tinta, Limpar Desenhos… fica disponível")

        let drawn = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        drawn.name = "painel-lapis-com-traco"
        drawn.lifetime = .keepAlways
        add(drawn)

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(wait(for: canvas) { ($0.value as? String ?? "").isEmpty }, "⌘Z tira o traço: \(canvas.value ?? "")")

        // A cor escolhida no painel ganha o estado de selecionada, e a anterior o perde.
        let blue = element("ink-color-007aff", in: app)
        let red = element("ink-color-e53935", in: app)
        blue.click()
        XCTAssertTrue(wait(for: blue) { $0.isSelected }, "o azul fica escolhido")
        red.click()
        XCTAssertTrue(wait(for: red) { $0.isSelected }, "o vermelho fica escolhido")
        XCTAssertFalse(blue.isSelected, "e o azul deixa de estar")

        // Nenhuma ferramenta: o clique volta a abrir o cartão (aqui, a pasta de exemplo).
        let none = element("ink-tool-none", in: app)
        none.click()
        XCTAssertTrue(wait(for: none) { $0.isSelected })
        XCTAssertFalse(pen.isSelected)
        let folder = app.buttons["The Cottage"].firstMatch
        folder.hover()
        XCTAssertTrue(wait(for: folder) { $0.isHittable }, "sem ferramenta, a pasta volta a receber o ponteiro")
        folder.click()
        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "sem ferramenta, o clique abre a pasta")

        // Dentro da pasta o painel continua na tela, mas só explica: desenhar só vale no mural.
        XCTAssertTrue(panel.exists, "o painel não some ao entrar numa pasta")
        XCTAssertTrue(wait(for: pen) { !$0.exists }, "as ferramentas saem de cena dentro da pasta")
        XCTAssertTrue(
            app.staticTexts["O desenho fica no mural, fora de pastas e páginas."].firstMatch.waitForExistence(timeout: 5),
            "o painel diz por que não há ferramentas")

        let inFolder = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        inFolder.name = "painel-desabilitado-na-pasta"
        inFolder.lifetime = .keepAlways
        add(inFolder)

        back.click()
        XCTAssertTrue(pen.waitForExistence(timeout: 5), "de volta ao mural, as ferramentas voltam")
        XCTAssertTrue(wait(for: pen) { $0.isEnabled }, "e valem")
    }
}
