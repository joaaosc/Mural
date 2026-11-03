import AppKit
import XCTest

/// O editor de texto como app separado (o padrão dos Ajustes): Janela › "Abrir Editor de Texto" abre o Editor do Mural, que aparece
/// como app próprio (Dock, ⌘-Tab, menus, janela) com o editor completo, continua aberto quando o Mural fecha e manda o texto de
/// volta ao Mural por "Colar no Mural…".
///
/// O auxiliar é achado pelo caminho, dentro do Mural em teste (`XCUIApplication(url:)`): pelo identificador, o XCTest pode achar
/// outra cópia construída. O texto do SwiftUI chega à acessibilidade como valor.
final class EditorHelperUITests: XCTestCase {
    private let helperIdentifier = "com.joaocosta.Mural.Editor"
    private let helperName = "Editor do Mural"
    private let menuItemTitle = "Abrir Editor de Texto"

    override func setUpWithError() throws {
        // Cada verificação é uma evidência independente: uma falha não esconde as seguintes.
        continueAfterFailure = true
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting". A opção dos Ajustes fica ligada, qualquer que seja o valor guardado.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "YES", "-uiTesting"]
        app.launch()
        app.activate()
        app.assertDefaultWindowSize()
        return app
    }

    /// O auxiliar de dentro do Mural em teste, fechado antes de começar.
    @MainActor
    private func helper() throws -> XCUIApplication {
        let muralURL = try XCTUnwrap(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural").first?.bundleURL)
        let editor = XCUIApplication(url: muralURL.appending(path: "Contents/Helpers/\(helperName).app"))
        editor.terminate()
        return editor
    }

    /// Abre o editor pelo menu Janela, como o painel da barra de menus faz.
    @MainActor
    private func openEditorFromMenu(in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: menuItemTitle).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o item deveria estar em um menu da barra")
        let menuIsHittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [menuIsHittable], timeout: 5), .completed)
        menu.click()
        app.menuItems[menuItemTitle].click()
    }

    /// Esvazia o campo do auxiliar e o fecha: sem texto, sair não pergunta nada.
    @MainActor
    private func closeEmpty(_ editor: XCUIApplication, field: XCUIElement) {
        guard editor.state != .notRunning else { return }
        editor.activate()
        field.click()
        editor.typeKey("a", modifierFlags: .command)
        editor.typeKey(.delete, modifierFlags: [])
        editor.terminate()
    }

    @MainActor
    private func attachScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func attachText(_ text: String, _ name: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testHelperOpensAsItsOwnAppWithTheFullEditorAndOutlivesTheMural() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do auxiliar deveria abrir")

        // App próprio: política normal (Dock e ⌘-Tab), nome próprio e pacote dentro do Mural.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        XCTAssertEqual(running?.activationPolicy, .regular)
        XCTAssertEqual(running?.localizedName, helperName)
        XCTAssertTrue(
            running?.bundleURL?.path.hasSuffix("Mural.app/Contents/Helpers/\(helperName).app") == true,
            "o auxiliar deveria rodar de dentro do Mural: \(running?.bundleURL?.path ?? "sem caminho")")

        // O Dock mostra um item com o nome do auxiliar, ao lado do Mural.
        let dock = XCUIApplication(bundleIdentifier: "com.apple.dock")
        let dockItems = dock.descendants(matching: .any)
        let helperInDock = dockItems.matching(NSPredicate(format: "label == %@ OR title == %@", helperName, helperName))
        XCTAssertTrue(helperInDock.firstMatch.waitForExistence(timeout: 5), "o Dock deveria ter o item do auxiliar")

        // Menus próprios do auxiliar: o do app com o nome dele, e Formatar com o negrito e o itálico do editor.
        let menuTitles = editor.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        attachText(menuTitles.joined(separator: "\n"), "Menus do auxiliar")
        XCTAssertTrue(menuTitles.contains(helperName), "o menu do app deveria ter o nome do auxiliar: \(menuTitles)")
        XCTAssertTrue(menuTitles.contains("Formatar"), "o auxiliar deveria ter o menu Formatar: \(menuTitles)")

        // O editor completo: o campo, a contagem de palavras e a barra com "Colar no mural…".
        XCTAssertTrue(window.descendants(matching: .any)["text-editor-window"].firstMatch.waitForExistence(timeout: 5))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "o campo de texto do editor")
        field.click()
        field.typeText("Visita à obra")
        let count = window.descendants(matching: .any)["text-editor-word-count"].firstMatch
        let threeWords = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "3 palavras", "3 palavras")
        let counted = XCTNSPredicateExpectation(predicate: threeWords, object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed, "a contagem acompanha o texto")
        XCTAssertTrue(window.buttons["Colar no mural…"].firstMatch.exists, "o botão Colar no mural… está na barra")
        attachScreen("Editor do Mural com o editor completo")

        // Abrir de novo pelo Mural traz o mesmo auxiliar para a frente, com o texto: nunca uma segunda cópia.
        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 10), "o auxiliar já aberto volta para a frente")
        XCTAssertEqual(NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).count, 1)
        XCTAssertEqual(field.value as? String, "Visita à obra", "com o texto que tinha")

        // ⌘Q no Mural: o auxiliar continua aberto, com o texto.
        mural.activate()
        mural.typeKey("q", modifierFlags: .command)
        if !mural.wait(for: .notRunning, timeout: 15) {
            attachScreen("Mural não saiu pelo ⌘Q")
            mural.terminate()
        }
        XCTAssertEqual(mural.state, .notRunning)
        XCTAssertTrue(
            editor.state == .runningForeground || editor.state == .runningBackground,
            "o auxiliar deveria continuar aberto depois que o Mural fecha")
        XCTAssertTrue(window.exists, "a janela do auxiliar continua")
        XCTAssertEqual(field.value as? String, "Visita à obra", "com o texto")
        attachScreen("Auxiliar depois do Mural fechar")

        closeEmpty(editor, field: field)
    }

    /// Ida e volta: o texto escrito no auxiliar vai ao Mural por "Colar no Mural…", a galeria do Mural cola num mural escolhido e o
    /// auxiliar mostra onde o texto foi parar.
    @MainActor
    func testHelperTextIsPastedIntoABoardThroughTheMuralGallery() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Comprar pão")

        // ⌘↩ no auxiliar (Arquivo › Colar no Mural…): o rascunho vai para a pasta do grupo e o Mural abre a galeria.
        editor.typeKey(.return, modifierFlags: .command)
        let gallery = mural.windows["Colar no Mural"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 15), "a galeria do Mural deveria abrir com o texto do auxiliar")
        let waiting = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 5), "o auxiliar diz que espera a escolha do mural")

        // O texto curto sugere o post-it, já escolhido; Return cola no mural do centro.
        let sticky = mural.descendants(matching: .any)["paste-destination-kind-sticky"].firstMatch
        XCTAssertTrue(sticky.waitForExistence(timeout: 5))
        let isSelected = NSPredicate { _, _ in sticky.isSelected }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isSelected, object: nil)], timeout: 5), .completed)
        attachScreen("Galeria do Mural com o texto do auxiliar")
        mural.activate()
        mural.typeKey(.return, modifierFlags: [])

        let galleryStatus = mural.descendants(matching: .any)["paste-destination-status"].firstMatch
        XCTAssertTrue(galleryStatus.waitForExistence(timeout: 10), "o resultado do colar aparece no Mural")
        let pasted = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Colado em", "Colado em")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pasted, object: galleryStatus)], timeout: 10), .completed,
            "o cartão entrou no mural")
        let board = (galleryStatus.label.isEmpty ? galleryStatus.value as? String : galleryStatus.label) ?? ""

        // O recibo chega ao auxiliar: a etiqueta diz o mesmo mural, e o texto continua no editor.
        let helperStatus = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pasted, object: helperStatus)], timeout: 10), .completed,
            "o auxiliar diz onde o texto foi colado")
        let helperSays = (helperStatus.label.isEmpty ? helperStatus.value as? String : helperStatus.label) ?? ""
        attachText("Mural: \(board)\nAuxiliar: \(helperSays)", "Resultado do colar")
        XCTAssertTrue(board.contains(helperSays) || helperSays.contains(board), "os dois falam do mesmo mural")
        XCTAssertEqual(field.value as? String, "Comprar pão", "o texto continua no editor")
        attachScreen("Auxiliar com o recibo do colar")

        closeEmpty(editor, field: field)
    }

    /// Com o Mural fechado, "Colar no Mural…" do auxiliar abre o Mural pelo endereço (`mural://paste?draft=<id>`): ele mostra só a
    /// galeria, sem a janela dos murais atrás. Fechar a galeria sem colar avisa o auxiliar, que sai da espera e diz "Cancelado no
    /// Mural". O Mural aberto assim recebe os argumentos de teste pelo auxiliar (`MuralLink.testArguments`).
    @MainActor
    func testHelperOpensTheClosedMuralWithOnlyTheGalleryAndHearsTheCancel() throws {
        let mural = launch()
        let editor = try helper()
        let muralURL = try XCTUnwrap(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural").first?.bundleURL)

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Ligar para a obra")

        // O Mural sai; o auxiliar continua com o texto.
        mural.terminate()
        XCTAssertTrue(mural.wait(for: .notRunning, timeout: 15), "o Mural deveria sair")
        XCTAssertTrue(editor.state == .runningForeground || editor.state == .runningBackground, "o auxiliar continua aberto")

        // ⌘↩ no auxiliar: o endereço abre o Mural que o contém.
        editor.activate()
        editor.typeKey(.return, modifierFlags: .command)
        let relaunched = XCUIApplication(url: muralURL)
        let gallery = relaunched.windows["Colar no Mural"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 30), "o Mural aberto pelo endereço deveria mostrar a galeria")
        let waiting = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 5), "o auxiliar diz que espera a escolha do mural")

        // Bem depois da conferência de janela do lançamento: só a galeria, sem a janela dos murais.
        _ = relaunched.windows["sem-janela-esperada"].waitForExistence(timeout: 3)
        let titles = relaunched.windows.allElementsBoundByIndex.map(\.title)
        attachText(titles.joined(separator: "\n"), "Janelas do Mural aberto pelo endereço")
        attachScreen("Mural aberto pelo endereço do auxiliar")
        XCTAssertEqual(titles, ["Colar no Mural"], "só a galeria, sem a janela dos murais: \(titles)")

        // Esc fecha a galeria sem colar: o auxiliar recebe o cancelamento.
        relaunched.activate()
        relaunched.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(gallery.waitForNonExistence(timeout: 10), "Esc fecha a galeria")
        let helperStatus = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        let cancelled = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Cancelado no Mural", "Cancelado no Mural")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: cancelled, object: helperStatus)], timeout: 10), .completed,
            "o auxiliar diz que o colar foi cancelado")
        attachScreen("Auxiliar depois do cancelamento")
        XCTAssertEqual(field.value as? String, "Ligar para a obra", "o texto continua no editor")

        relaunched.terminate()
        closeEmpty(editor, field: field)
    }
}
