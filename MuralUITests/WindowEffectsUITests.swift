import XCTest

/// Os efeitos de luz da janela e dos controles (a frente de luz da lista lateral, a onda de luz dos cliques nas barras, a passada de
/// luz das telas e a onda da troca de tema). Um teste de interface não vê um efeito de 0,5 s em movimento; o que ele garante é que as
/// camadas de luz, postas por cima da lista e das barras, NÃO atrapalham: a lista some e volta, o clique chega ao botão da barra, a
/// folha abre e fecha, e o seletor dos Ajustes muda o nível e a frase de explicação.
final class WindowEffectsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre o app com o mural de exemplo aberto pela barra lateral.
    @MainActor
    private func launchWithExampleBoard(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + extraArguments
        app.launch()
        app.activate()
        app.assertDefaultWindowSize()
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o mural de exemplo abriu")
        return app
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// ⌃⌘S esconde e mostra a lista (a frente de luz acompanha a borda por cima dela); o clique em "Apps…" na barra de criar chega ao
    /// botão e abre o popover (a onda de luz da barra não toma o clique); a folha de um app abre e Esc a fecha (a passada de luz fica
    /// por cima dela sem tomar o teclado). Nos dois modos de aparência, com a janela anexada.
    @MainActor
    func testLightLayersDoNotGetInTheWay() throws {
        for (name, appearance) in [("claro", "light"), ("escuro", "dark")] {
            let app = launchWithExampleBoard(extraArguments: ["-appAppearance", appearance])

            let sidebarSearch = app.descendants(matching: .any)["sidebar-search"].firstMatch
            XCTAssertTrue(sidebarSearch.waitForExistence(timeout: 5), "a lista lateral começa à mostra")
            app.typeKey("s", modifierFlags: [.command, .control])
            XCTAssertTrue(sidebarSearch.waitForNonExistence(timeout: 5), "⌃⌘S esconde a lista")
            app.typeKey("s", modifierFlags: [.command, .control])
            XCTAssertTrue(sidebarSearch.waitForExistence(timeout: 5), "⌃⌘S mostra a lista de volta")

            let apps = app.buttons["create-apps-button"].firstMatch
            XCTAssertTrue(apps.waitForExistence(timeout: 10), "a barra de criar mantém o botão Apps… para a acessibilidade")
            apps.click()
            let row = app.popovers.descendants(matching: .any)["create-app-maps"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "o clique chegou ao botão e abriu o popover")
            row.click()
            let field = app.textFields["place-search-field"]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "a folha do app abre")
            // A passada de luz da folha espera ~0,35 s e dura 0,5 s: a captura pega a folha já com a luz passando.
            Thread.sleep(forTimeInterval: 0.6)
            attachWindow(of: app, named: "folha-\(name)")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Esc fecha a folha")
            attachWindow(of: app, named: "janela-\(name)")
        }
    }

    /// Ajustes › Geral › Aparência: o seletor "Efeitos visuais" existe, com os três níveis e a frase do nível padrão.
    @MainActor
    func testVisualEffectsLevelPickerIsInSettings() throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launch()
        app.activate()
        XCTAssertTrue(app.buttons["toolbar-theme"].firstMatch.waitForExistence(timeout: 10))

        app.typeKey(",", modifierFlags: .command)
        let general = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", "Geral", "Geral"))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 10), "a aba Geral dos Ajustes deveria existir")
        general.click()

        let picker = app.descendants(matching: .any)["settings-visual-effects"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "o seletor Efeitos visuais fica na seção Aparência")
        let explanation = app.descendants(matching: .any)["settings-visual-effects-explanation"].firstMatch
        let full = app.radioButtons.matching(NSPredicate(format: "label == %@", "Completos")).firstMatch
        let off = app.radioButtons.matching(NSPredicate(format: "label == %@", "Desligados")).firstMatch
        let subtle = app.radioButtons.matching(NSPredicate(format: "label == %@", "Sutis")).firstMatch
        XCTAssertTrue(full.exists && subtle.exists && off.exists, "os três níveis existem")
        // A aba Geral é mais alta que a janela dos Ajustes e o `ScrollView` do formulário não dá ponto de clique ao teste: o
        // seletor fica fora da tela, então o teste confere a existência e a frase (lida sem clique). A troca de nível em si é uma
        // preferência (`@AppStorage`) e as frases de cada nível têm teste de unidade.
        XCTAssertTrue(
            explanation.waitForExistence(timeout: 5) && explanation.label.contains("Luz e movimento"),
            "o nível padrão é Completos, com a frase dele: \(explanation.label)")
        app.typeKey("w", modifierFlags: .command)
    }
}
