import AppKit
import XCTest

/// Cartões de app da Apple (Atalhos, Mapas) criados de verdade: ⌘V com o que o "Copiar Link" deixa na área de transferência
/// e a folha do botão da barra. Sem rede, o mapa pode faltar: o teste não exige a imagem.
final class AppLinksUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        // Nenhum teste herda o link copiado pelo anterior.
        NSPasteboard.general.clearContents()
    }

    /// Nome único por teste: o cartão repetido na mesma pasta não vira outro (dedupe) e esconderia uma criação que falhou.
    private func uniqueName(_ base: String) -> String {
        "\(base)-\(UUID().uuidString.prefix(6))"
    }

    private func copyToPasteboard(_ address: String, name: String? = nil) {
        let entry = NSPasteboardItem()
        entry.setString(address, forType: .URL)
        if let name { entry.setString(name, forType: NSPasteboard.PasteboardType("public.url-name")) }
        entry.setString(address, forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([entry])
    }

    @MainActor
    private func launch(dark: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments =
            ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + (dark ? ["-appAppearance", "dark"] : []) + extra
        app.launchInPortuguese()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5), "o botão da barra lateral fica ao lado dos semáforos")
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    @MainActor
    private func pasteLink(_ address: String, name: String? = nil, in app: XCUIApplication) {
        copyToPasteboard(address, name: name)
        app.typeKey("v", modifierFlags: .command)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPastedShortcutLinkShowsRunButtonOnOwnBoard() throws {
        let app = launch()
        let name = uniqueName("Resumo")
        pasteLink("shortcuts://run-shortcut?name=\(name)", in: app)
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), "⌘V com um link do Atalhos deveria criar o cartão")
        let run = app.buttons["Rodar \(name)"]
        XCTAssertTrue(run.waitForExistence(timeout: 5), "no mural próprio o cartão do Atalhos tem o botão Rodar, com o nome do atalho")
        XCTAssertEqual(run.identifier, "shortcut-run")
        attach(app, "atalhos-claro")
    }

    @MainActor
    func testShortcutCardOnImportedBoardHasNoRunButton() throws {
        let app = launch(extra: ["-uiTestingImportedBoard"])
        let name = uniqueName("Resumo")
        pasteLink("shortcuts://run-shortcut?name=\(name)", in: app)
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), "o cartão é criado também no mural importado")
        XCTAssertTrue(
            app.descendants(matching: .any)["shortcut-run"].firstMatch.waitForNonExistence(timeout: 2),
            "mural importado de arquivo nunca roda atalho")
    }

    @MainActor
    func testPastedMapsLinkShowsNameAndAddress() throws {
        let app = launch()
        let name = uniqueName("Centro")
        pasteLink("https://maps.apple.com/place?coordinate=-23.5505,-46.6333&name=\(name)&address=S%C3%A3o%20Paulo", in: app)
        let card = app.buttons[name]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com um link do Mapas deveria criar o cartão")
        let hasAddress = NSPredicate(format: "value CONTAINS %@", "São Paulo")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: hasAddress, object: card)], timeout: 5), .completed)
        // Sem rede a imagem não vem e o cartão mostra o pino de reserva: a captura vale nos dois casos.
        attach(app, "mapas-claro")
    }

    /// Abre "Apps…" na barra e escolhe a linha do app no popover.
    @MainActor
    private func openAppSource(_ app: XCUIApplication, _ rawValue: String) {
        let apps = app.buttons["create-apps-button"].firstMatch
        XCTAssertTrue(apps.waitForExistence(timeout: 10), "a barra tem o botão Apps…")
        apps.click()
        let row = app.popovers.descendants(matching: .any)["create-app-\(rawValue)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "o popover lista \(rawValue)")
        row.click()
    }

    /// "Contatos" no popover Apps… (o seletor é falso em `-uiTesting`: um contato de exemplo, sem painel nem agenda de verdade) cria
    /// o cartão estilizado com os três botões de ação, e ⌘Z o tira. Os botões não são clicados: abririam o FaceTime, o Mensagens e o
    /// Mail de quem roda o teste.
    @MainActor
    private func checkContactCardFromApps(dark: Bool) throws {
        let app = launch(dark: dark)
        openAppSource(app, "contacts")
        let card = app.buttons["Contato, Beatriz Almeida"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "escolher Contatos deveria criar o cartão com o rótulo \"Contato, <nome>\"")
        for (id, label) in [
            ("contact-action-call", "Ligar para Beatriz Almeida"),
            ("contact-action-message", "Enviar mensagem para Beatriz Almeida"),
            ("contact-action-email", "Escrever para Beatriz Almeida"),
        ] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "o cartão tem o botão \(id)")
            XCTAssertEqual(button.label, label)
            XCTAssertGreaterThanOrEqual(button.frame.width, 28, "o alvo de clique de \(id) tem ao menos 28 pt")
        }
        attach(app, dark ? "contato-escuro" : "contato-claro")
        // O cartão sozinho, na resolução da tela, para julgar texto, véu e botões de perto.
        let closeUp = XCTAttachment(screenshot: card.screenshot())
        closeUp.name = dark ? "contato-cartao-escuro" : "contato-cartao-claro"
        closeUp.lifetime = .keepAlways
        add(closeUp)

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "⌘Z deveria tirar o cartão de contato")
    }

    @MainActor
    func testContactsFromAppsPopoverCreatesCardAndUndoRemovesIt() throws {
        try checkContactCardFromApps(dark: false)
    }

    @MainActor
    func testContactsFromAppsPopoverCreatesCardInDarkAppearance() throws {
        try checkContactCardFromApps(dark: true)
    }

    @MainActor
    func testEscapeClosesSheet() throws {
        let app = launch()
        openAppSource(app, "maps")
        let zone = app.textFields["place-search-field"]
        XCTAssertTrue(zone.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(zone.waitForNonExistence(timeout: 5), "Esc fecha a folha")
    }

    /// O teclado está no elemento: só a descrição de depuração mostra isso (linha `Attributes:`), não há propriedade pública.
    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        element.debugDescription.split(separator: "\n").first { $0.contains("Attributes:") }?.contains("Keyboard Focused") ?? false
    }

    /// Nome do app como o Mural o mostra no título das folhas: o do Finder neste Mac (sem a extensão), ou o de reserva em pt-br.
    private func appName(_ bundleID: String, fallback: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return fallback }
        let shown = FileManager.default.displayName(atPath: url.path)
        let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
        return name.isEmpty ? fallback : name
    }

    /// Cada folha de "adicionar por app" abre com o campo de busca com o teclado (pedido de novo quando a folha assenta) e fecha
    /// com Esc.
    @MainActor
    func testEverySheetOpensWithFocusedSearchAndEscapeCloses() throws {
        let app = launch()
        let maps = appName("com.apple.Maps", fallback: "Mapas")
        let weather = appName("com.apple.weather", fallback: "Tempo")
        let shortcuts = appName("com.apple.shortcuts", fallback: "Atalhos")
        let opens: [(name: String, title: String, field: String, open: () -> Void)] = [
            ("Lugares", "Adicionar do app \(maps)", "place-search-field", { self.openAppSource(app, "maps") }),
            ("Tempo", "Adicionar do app \(weather)", "place-search-field", { self.openAppSource(app, "weather") }),
            ("Livros", "Adicionar do app Livros", "book-search-field", { self.openAppSource(app, "books") }),
            ("Atalhos", "Adicionar do app \(shortcuts)", "shortcut-picker-search", { self.openAppSource(app, "shortcuts") }),
            (
                "Calendário", "Adicionar do app Calendário", "calendar-picker-search",
                { app.buttons["create-calendar-button"].firstMatch.click() }
            ),
            ("Lembretes", "Adicionar do app Lembretes", "reminder-picker-search", { app.buttons["Lembretes…"].firstMatch.click() }),
        ]
        for sheet in opens {
            sheet.open()
            let field = app.textFields[sheet.field]
            // Dentro da folha: o item de menu de mesmo nome existe no app inteiro e faria a conferência passar sem a folha.
            let header = app.sheets.firstMatch.descendants(matching: .any).matching(
                NSPredicate(format: "label BEGINSWITH %@", sheet.title)
            ).firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 5), "\(sheet.name): cabeçalho \(sheet.title)")
            XCTAssertTrue(field.waitForExistence(timeout: 5), "\(sheet.name): a folha tem o campo de busca")
            let focused = NSPredicate { _, _ in self.hasKeyboardFocus(field) }
            XCTAssertEqual(
                XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: focused, object: nil)], timeout: 5), .completed,
                "\(sheet.name): o campo de busca abre com o teclado")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(field.waitForNonExistence(timeout: 5), "\(sheet.name): Esc fecha a folha")
        }
    }

    @MainActor
    func testDarkAppearanceCaptures() throws {
        let app = launch(dark: true)
        let shortcut = uniqueName("Resumo")
        pasteLink("shortcuts://run-shortcut?name=\(shortcut)", in: app)
        XCTAssertTrue(app.buttons[shortcut].waitForExistence(timeout: 5))
        attach(app, "atalhos-escuro")
    }

    @MainActor
    func testMapsSheetCreatesPlaceCard() throws {
        let app = launch()
        openAppSource(app, "maps")
        let field = app.textFields["place-search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Centro")
        let row = app.descendants(matching: .any)["place-search-row-0"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a busca falsa sugere o Centro")
        row.click()
        attach(app, "folha-mapas")
        let add = app.buttons["place-search-add"]
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: add)], timeout: 5), .completed)
        add.click()
        XCTAssertTrue(app.buttons["Centro"].waitForExistence(timeout: 5), "o cartão do lugar deveria aparecer")
    }

    @MainActor
    func testCalendarPickerCreatesEventCard() throws {
        let app = launch()
        // O Calendário tem botão próprio na barra, ao lado de Lembretes…; não está mais no popover Apps….
        let button = app.buttons["create-calendar-button"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "a barra tem o botão Calendário…")
        button.click()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "calendar-picker-event-ev-1-"))
            .firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a folha lista os eventos do calendário falso")
        row.click()
        attach(app, "folha-calendario")
        let add = app.descendants(matching: .any)["calendar-picker-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "a folha tem o botão Adicionar")
        XCTAssertTrue(add.isEnabled, "com um evento marcado, Adicionar habilita")
        // Escolher o calendário "Pessoal" esconde o evento do calendário "Trabalho" (o marcado continua marcado).
        let calendars = app.descendants(matching: .any)["calendar-picker-calendars"].firstMatch
        XCTAssertTrue(calendars.waitForExistence(timeout: 5), "a folha tem a coluna de calendários")
        calendars.staticTexts["Pessoal"].firstMatch.click()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "o filtro por calendário esconde o evento de outro calendário")
        calendars.staticTexts["Todos"].firstMatch.click()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        add.click()
        let card = app.buttons["Reunião de planejamento"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o cartão do evento deveria aparecer")
        XCTAssertTrue((card.value as? String ?? "").contains("Evento do Calendário"), "valor: \(String(describing: card.value))")
        attach(app, "calendario-claro")
    }

    /// As folhas de Lembretes e de Calendário têm o botão para criar no app nativo (nos testes ele só registra o pedido no falso).
    @MainActor
    private func checkNativeCreateButtons(dark: Bool) throws {
        let app = launch(dark: dark)
        let suffix = dark ? "escuro" : "claro"
        app.buttons["Lembretes…"].firstMatch.click()
        let reminders = app.buttons["reminder-picker-create"].firstMatch
        XCTAssertTrue(reminders.waitForExistence(timeout: 10), "a folha de Lembretes tem Criar no Lembretes…")
        reminders.click()
        XCTAssertTrue(reminders.exists, "a folha segue aberta depois do pedido")
        attach(app, "folha-lembretes-criar-\(suffix)")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(reminders.waitForNonExistence(timeout: 5))
        app.buttons["create-calendar-button"].firstMatch.click()
        let calendar = app.buttons["calendar-picker-create"].firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 10), "a folha de Calendário tem Criar no Calendário…")
        calendar.click()
        XCTAssertTrue(calendar.exists, "a folha segue aberta depois do pedido")
        attach(app, "folha-calendario-criar-\(suffix)")
    }

    @MainActor
    func testPickerSheetsOfferCreatingInNativeApp() throws { try checkNativeCreateButtons(dark: false) }

    @MainActor
    func testPickerSheetsOfferCreatingInNativeAppDark() throws { try checkNativeCreateButtons(dark: true) }

    @MainActor
    func testShortcutPickerCreatesCard() throws {
        let app = launch()
        openAppSource(app, "shortcuts")
        let row = app.descendants(matching: .any)["shortcut-picker-row-fake-1"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a folha lista os atalhos do falso")
        row.click()
        attach(app, "folha-atalhos")
        let add = app.descendants(matching: .any)["shortcut-picker-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "a folha tem o botão Adicionar")
        XCTAssertTrue(add.isEnabled, "com um atalho marcado, Adicionar habilita")
        add.click()
        XCTAssertTrue(app.buttons["Resumo do dia"].waitForExistence(timeout: 5), "o cartão do atalho deveria aparecer")
    }

    @MainActor
    func testShortcutPickerDeniedOffersSettingsAndPaste() throws {
        let app = launch(extra: ["-uiTestingShortcutsDenied"])
        openAppSource(app, "shortcuts")
        XCTAssertTrue(
            app.descendants(matching: .any)["shortcut-picker-denied"].firstMatch.waitForExistence(timeout: 5),
            "sem permissão, a folha explica e oferece os Ajustes do Sistema")
        XCTAssertTrue(app.buttons["shortcut-picker-paste"].exists, "o link colado continua possível")
        attach(app, "folha-atalhos-negado")
    }

    @MainActor
    private func addWeatherCard(in app: XCUIApplication) {
        openAppSource(app, "weather")
        let field = app.textFields["place-search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("São Paulo")
        let row = app.descendants(matching: .any)["place-search-row-0"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a busca falsa sugere São Paulo")
        row.click()
        let add = app.buttons["place-search-add"]
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: add)], timeout: 5), .completed)
        add.click()
        let card = app.buttons["São Paulo"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o cartão do Tempo deveria aparecer")
        let hasForecast = NSPredicate(format: "value CONTAINS %@", "23 graus")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: hasForecast, object: card)], timeout: 10), .completed,
            "a previsão falsa deveria chegar ao cartão: \(String(describing: card.value))")
        let sources = app.descendants(matching: .any)["weather-data-sources"].firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 5), "as fontes da previsão devem ter um controle próprio")
        XCTAssertTrue(sources.isHittable)
        XCTAssertFalse(card.descendants(matching: .any)["weather-data-sources"].exists)
    }

    /// Apps… → Livros → buscar (a busca falsa devolve sempre os mesmos três livros) → escolher a linha → Adicionar: o cartão de
    /// capa dura aparece com o rótulo "Livro, título, de autor".
    @MainActor
    private func addBook(_ app: XCUIApplication, row index: Int, label: String, attachingSheetAs sheetName: String? = nil) {
        openAppSource(app, "books")
        let field = app.textFields["book-search-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a folha de livros tem o campo de busca")
        field.click()
        field.typeText("Machado")
        let row = app.descendants(matching: .any)["book-search-row-\(index)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "a busca falsa devolve a linha \(index)")
        row.click()
        if let sheetName { attach(app, sheetName) }
        let add = app.buttons["book-search-add"]
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: add)], timeout: 5), .completed)
        add.click()
        XCTAssertTrue(app.buttons[label].waitForExistence(timeout: 5), "o cartão \(label) deveria aparecer")
    }

    private let casmurro = "Livro, Dom Casmurro, de Machado de Assis"
    private let longTitle = "Livro, Um Título Muito Longo Que Não Cabe em Uma Linha Só da Capa de Tecido"

    @MainActor
    func testBookSearchCreatesCoverCardAndUndoRemovesIt() throws {
        let app = launch()
        addBook(app, row: 0, label: casmurro, attachingSheetAs: "folha-livros")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(app.buttons[casmurro].waitForNonExistence(timeout: 5), "⌘Z tira o cartão criado")
    }

    /// Um livro com capa (a falsa, sem rede) e um sem capa nem autor, lado a lado, no claro e no escuro.
    @MainActor
    private func captureBookCards(dark: Bool) {
        let app = launch(dark: dark)
        addBook(app, row: 0, label: casmurro)
        addBook(app, row: 2, label: longTitle)
        // A capa baixa depois de o cartão nascer: dá tempo antes da captura.
        _ = XCTWaiter().wait(for: [XCTestExpectation()], timeout: 1.5)
        attach(app, dark ? "livros-escuro" : "livros-claro")
    }

    @MainActor
    func testBookCardsLightCapture() throws { captureBookCards(dark: false) }

    @MainActor
    func testBookCardsDarkCapture() throws { captureBookCards(dark: true) }

    /// O item "Adicionar do app Livros…" do menu Arquivo abre a mesma folha de busca.
    @MainActor
    func testFileMenuOpensBookSearch() throws {
        let app = launch()
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5))
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        // O nome do menu do sistema segue o idioma do Mac que roda o teste.
        let candidates = ["Arquivo", "File"].map { app.menuBars.menuBarItems[$0].firstMatch }
        let file = candidates.first { $0.waitForExistence(timeout: 3) } ?? candidates[0]
        let titles = app.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        XCTAssertTrue(file.exists, "o menu Arquivo deveria estar na barra: \(titles)")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: file)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed)
        file.click()
        let item = file.menuItems["Adicionar do app Livros…"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "o menu Arquivo tem Adicionar do app Livros…")
        item.click()
        XCTAssertTrue(app.textFields["book-search-field"].waitForExistence(timeout: 5), "o item abre a folha de busca de livros")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testWeatherSheetCreatesForecastCard() throws {
        let app = launch()
        addWeatherCard(in: app)
        attach(app, "tempo-claro")
    }

    @MainActor
    func testWeatherDarkCapture() throws {
        let app = launch(dark: true)
        addWeatherCard(in: app)
        attach(app, "tempo-escuro")
    }
}
