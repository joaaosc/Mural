import AppKit
import XCTest

/// Pastas de murais, favoritos e seções recolhidas na barra lateral, de ponta a ponta: o que a pessoa faz pela barra de
/// ferramentas e pelos menus de contexto, e o que continua depois de fechar e reabrir o app.
final class LibraryOrganizationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre o app com a barra lateral à mostra e, se `opensDraft`, o mural de exemplo numa aba. Reaberto sem abrir o
    /// rascunho, o app fica sem abas (a janela de teste não restaura as abas).
    @MainActor
    private func launch(_ argument: String = "-uiTesting", opensDraft: Bool = true, extraArguments: [String] = [])
        -> XCUIApplication
    {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", argument] + extraArguments
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        guard opensDraft else {
            XCTAssertTrue(app.descendants(matching: .any)["sidebar-search"].firstMatch.waitForExistence(timeout: 10))
            return app
        }
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho abre no mural")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        if !app.descendants(matching: .any)["sidebar-search"].firstMatch.waitForExistence(timeout: 2) {
            sidebarButton.click()
        }
        XCTAssertTrue(app.descendants(matching: .any)["sidebar-search"].firstMatch.waitForExistence(timeout: 5))
        return app
    }

    /// Um mural novo pelo "+", que abre numa aba.
    @MainActor
    private func createBoard(_ name: String, in app: XCUIApplication) {
        app.buttons["new-board-button"].firstMatch.click()
        let field = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("\(name)\r")
        let tab = app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "o mural \(name) abre numa aba")
    }

    /// A linha do mural na barra lateral (e não a aba de mesmo nome).
    @MainActor
    private func sidebarRow(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-board-entry-' AND label == %@", name)).firstMatch
    }

    @MainActor
    private func wait(_ timeout: TimeInterval = 5, until condition: @escaping () -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in condition() }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
    }

    /// Devolve o formato da galeria (lista ou grade) ao de antes do teste, sem afirmar nada: só clica se o formato atual difere.
    /// Idempotente, então serve de `addTeardownBlock`, que roda em qualquer desfecho; com um mural na frente, volta à galeria pela casa.
    @MainActor
    private static func restoreGalleryFormat(list wasList: Bool, in app: XCUIApplication) {
        guard app.state != .notRunning else { return }
        let list = app.descendants(matching: .any)["gallery-list"].firstMatch
        if !list.exists {
            let home = app.descendants(matching: .any)["toolbar-home"].firstMatch
            guard home.exists else { return }
            home.click()
        }
        guard list.waitForExistence(timeout: 5) else { return }
        let isList = (list.value as? Int) == 1 || (list.value as? String) == "1"
        guard isList != wasList else { return }
        app.descendants(matching: .any)[wasList ? "gallery-list" : "gallery-grid"].firstMatch.click()
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Cria uma pasta pela barra de ferramentas, move um mural para ela pelo menu de contexto, recolhe "Outros murais", e a
    /// seção continua recolhida depois de reabrir o app.
    @MainActor
    func testFolderMoveAndCollapsedSectionSurviveRelaunch() throws {
        let app = launch()
        createBoard("Mural Alfa", in: app)
        createBoard("Mural Beta", in: app)

        let newFolder = app.buttons["sidebar-new-folder"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5), "o botão de pasta nova fica na barra da janela")
        XCTAssertTrue(wait { newFolder.isEnabled }, "o botão espera o índice de pastas carregar")
        newFolder.click()
        let folderName = app.textFields["Nome da pasta"].firstMatch
        XCTAssertTrue(folderName.waitForExistence(timeout: 5), "a folha pede o nome da pasta")
        folderName.click()
        folderName.typeText("Projetos\r")
        let folderHeader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-folder-' AND label CONTAINS 'Projetos'")).firstMatch
        XCTAssertTrue(folderHeader.waitForExistence(timeout: 5), "a pasta aparece na barra lateral")
        XCTAssertEqual(folderHeader.value as? String, "0 murais")

        // Mover pelo menu de contexto da linha.
        let alfa = sidebarRow("Mural Alfa", in: app)
        XCTAssertTrue(alfa.waitForExistence(timeout: 5))
        alfa.rightClick()
        let move = app.menuItems["Mover para"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5), "o menu da linha tem Mover para")
        move.hover()
        app.menuItems["Projetos"].firstMatch.click()
        XCTAssertTrue(wait { folderHeader.value as? String == "1 mural" }, "o mural entra na pasta")
        // Aberto numa aba, ele aparece em "Murais abertos" e também dentro da pasta.
        let alfaRows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'saved-board-entry-' AND label == %@", "Mural Alfa"))
        XCTAssertTrue(wait { alfaRows.count == 2 }, "a linha do mural aparece também dentro da pasta")

        // Fecha a aba de Beta: sem aba, ele vai para "Outros murais".
        let betaTab = app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", "Mural Beta"))
            .firstMatch
        betaTab.click()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(betaTab.waitForNonExistence(timeout: 5))
        let othersToggle = app.buttons["sidebar-section-toggle-others"].firstMatch
        XCTAssertTrue(othersToggle.waitForExistence(timeout: 5), "Outros murais tem o chevron")
        XCTAssertTrue(sidebarRow("Mural Beta", in: app).waitForExistence(timeout: 5))
        capture(app, "sidebar-pastas")

        othersToggle.click()
        XCTAssertTrue(sidebarRow("Mural Beta", in: app).waitForNonExistence(timeout: 5), "a seção recolhida só mostra o cabeçalho")
        XCTAssertEqual(othersToggle.value as? String, "Recolhida")
        capture(app, "sidebar-recolhido")

        app.terminate()
        // Sem abrir o rascunho: sem abas, ele estaria em "Outros murais", recolhida.
        let reopened = launch("-uiTestingKeep", opensDraft: false)
        let reopenedToggle = reopened.buttons["sidebar-section-toggle-others"].firstMatch
        XCTAssertTrue(reopenedToggle.waitForExistence(timeout: 10))
        XCTAssertTrue(wait { reopenedToggle.value as? String == "Recolhida" }, "o recolhimento continua depois de reabrir")
        XCTAssertFalse(sidebarRow("Mural Beta", in: reopened).exists)
        let reopenedFolder = reopened.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-folder-' AND label CONTAINS 'Projetos'")).firstMatch
        XCTAssertTrue(reopenedFolder.waitForExistence(timeout: 5), "a pasta continua depois de reabrir")
        XCTAssertEqual(reopenedFolder.value as? String, "1 mural")

        reopenedToggle.click()
        XCTAssertTrue(sidebarRow("Mural Beta", in: reopened).waitForExistence(timeout: 5), "expandir mostra os murais de novo")
    }

    @MainActor
    func testCreateFolderFromLazySidebarRow() throws {
        let app = launch()
        createBoard("Mural de Teste", in: app)
        let row = sidebarRow("Mural de Teste", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.rightClick()
        let move = app.menuItems["board-menu-move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.hover()
        let createFolder = move.menuItems["Nova Pasta de Murais…"].firstMatch
        XCTAssertTrue(createFolder.waitForExistence(timeout: 5))
        createFolder.click()

        let name = app.textFields["Nome da pasta"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Criar e Mover"].firstMatch.exists)
        name.click()
        name.typeText("Projetos\r")
        let folder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-folder-' AND label CONTAINS 'Projetos'"))
            .firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { folder.value as? String == "1 mural" })
        capture(app, "pasta-criada-pelo-menu-do-mural")
    }

    /// Abre a folha de pasta nova pelo botão da barra e devolve a folha.
    @MainActor
    private func openNewFolderSheet(in app: XCUIApplication) -> XCUIElement {
        let newFolder = app.buttons["sidebar-new-folder"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { newFolder.isEnabled }, "o botão espera o índice de pastas carregar")
        newFolder.click()
        let name = app.textFields["folder-editor-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "a folha de pasta abre")
        return app.sheets.firstMatch
    }

    /// Anexa só a folha (nunca a tela inteira).
    @MainActor
    private func captureSheet(_ sheet: XCUIElement, _ name: String) {
        let shot = XCTAttachment(screenshot: sheet.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func folderHeader(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-folder-' AND label CONTAINS %@", name)).firstMatch
    }

    /// A folha de pasta: escolhe cor e símbolo ao criar (o ícone da seção muda: estado no rótulo) e depois edita tudo pela
    /// "Renomear…" do cabeçalho, voltando à cor automática e sem ícone.
    @MainActor
    func testFolderSheetCreatesWithColorAndSymbolThenEdits() throws {
        let app = launch(opensDraft: false)
        let sheet = openNewFolderSheet(in: app)
        let name = app.textFields["folder-editor-name"].firstMatch
        name.typeText("Projetos")
        let red = app.buttons["folder-editor-color-red"].firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 5))
        red.click()
        XCTAssertTrue(wait { red.isSelected }, "a cor escolhida fica marcada")
        let star = app.buttons["folder-editor-symbol-star.fill"].firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.click()
        XCTAssertTrue(wait { star.isSelected }, "o símbolo escolhido fica marcado")
        captureSheet(sheet, "folha-pasta-nova-claro")
        app.buttons["folder-editor-confirm"].firstMatch.click()

        let header = folderHeader("Projetos", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 5), "a pasta aparece na barra lateral")
        XCTAssertTrue(
            wait { header.label.contains("cor Vermelho") && header.label.contains("ícone Estrela") },
            "o rótulo diz a cor e o ícone: \(header.label)")
        capture(app, "pasta-na-barra-lateral")

        // Editar: nome novo, cor automática e sem ícone.
        header.rightClick()
        let rename = app.menuItems["Renomear…"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.click()
        let editName = app.textFields["folder-editor-name"].firstMatch
        XCTAssertTrue(editName.waitForExistence(timeout: 5), "a folha de edição abre")
        XCTAssertEqual(editName.value as? String, "Projetos", "a folha parte do nome atual")
        XCTAssertTrue(app.buttons["folder-editor-color-red"].firstMatch.isSelected, "e da cor atual")
        editName.typeKey("a", modifierFlags: .command)
        editName.typeText("Obras")
        app.buttons["folder-editor-color-auto"].firstMatch.click()
        app.buttons["folder-editor-no-icon"].firstMatch.click()
        app.buttons["folder-editor-confirm"].firstMatch.click()

        let edited = folderHeader("Obras", in: app)
        XCTAssertTrue(edited.waitForExistence(timeout: 5), "o novo nome aparece")
        XCTAssertTrue(wait { !edited.label.contains("cor ") && !edited.label.contains("ícone") }, "automática e sem ícone: \(edited.label)")
    }

    /// O emoji da folha: o campo guarda só o último emoji válido colado (a captura sai na aparência do sistema, não da view).
    @MainActor
    func testFolderSheetKeepsOnlyValidEmoji() throws {
        let app = launch(opensDraft: false)
        let sheet = openNewFolderSheet(in: app)
        app.textFields["folder-editor-name"].firstMatch.typeText("Aulas")
        app.buttons["folder-editor-color-blue"].firstMatch.click()
        app.buttons["folder-editor-emoji-button"].firstMatch.click()
        let emoji = app.textFields["folder-editor-emoji"].firstMatch
        XCTAssertTrue(emoji.waitForExistence(timeout: 5), "o campo de emoji aparece")
        // O seletor de caracteres do sistema abre com atraso e fica com o teclado: espera ele assentar, devolve o foco ao campo
        // da folha com um clique e cola (o teclado sintético não digita emoji de forma confiável).
        _ = wait(2) { false }
        emoji.click()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("x🎓", forType: .string)
        emoji.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(wait { (emoji.value as? String) == "🎓" }, "só o emoji fica no campo: \(String(describing: emoji.value))")
        captureSheet(sheet, "folha-pasta-emoji")
        // O seletor de caracteres do sistema pode ter aberto: a folha continua a do app.
        app.buttons["folder-editor-confirm"].firstMatch.click()
        let header = folderHeader("Aulas", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { header.label.contains("ícone 🎓") }, "o emoji vira o ícone: \(header.label)")
    }

    /// "Renomear…" no menu da linha de um mural fechado.
    @MainActor
    func testRenameClosedBoardFromSidebarMenu() throws {
        let app = launch()
        createBoard("Mural Gama", in: app)
        let tab = app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", "Mural Gama")).firstMatch
        tab.click()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(tab.waitForNonExistence(timeout: 5), "o mural fecha")
        let row = sidebarRow("Mural Gama", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.rightClick()
        let rename = app.menuItems["Renomear…"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "o menu da linha tem Renomear…")
        rename.click()
        let field = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Mural Gama", "a folha parte do nome atual")
        field.typeKey("a", modifierFlags: .command)
        field.typeText("Mural Delta\r")
        XCTAssertTrue(sidebarRow("Mural Delta", in: app).waitForExistence(timeout: 10), "o nome novo aparece na barra lateral")
        XCTAssertTrue(sidebarRow("Mural Gama", in: app).waitForNonExistence(timeout: 5), "e o antigo some")
    }

    /// Favoritos e pastas ilegíveis (arquivo de versão futura na biblioteca dos testes): o aviso da lista oferece "Recomeçar…", que
    /// pede confirmação, guarda o arquivo ao lado e devolve a lista a um estado gravável (o botão de nova pasta volta a funcionar).
    @MainActor
    func testReadOnlyOrganizationNoticeOffersStartOver() throws {
        let app = launch(extraArguments: ["-uiTestingUnreadableOrganization"])
        let notice = app.descendants(matching: .any)["sidebar-organization-readonly"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "o arquivo ilegível acende o aviso da lista")
        let newFolder = app.buttons["sidebar-new-folder"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5))
        XCTAssertFalse(newFolder.isEnabled, "somente leitura: sem criar pasta")
        capture(app, "organizacao-somente-leitura")

        // O botão de estilo link aparece como "Link" na árvore de acessibilidade, não como botão.
        let reset = app.descendants(matching: .any)["sidebar-organization-reset"].firstMatch
        XCTAssertTrue(reset.waitForExistence(timeout: 5), "o aviso tem o botão Recomeçar…")
        reset.click()
        let confirm = app.sheets.buttons["Recomeçar"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "pede confirmação antes de mexer no arquivo")
        confirm.click()

        XCTAssertTrue(notice.waitForNonExistence(timeout: 10), "recomeçado, o aviso some")
        XCTAssertTrue(wait(10) { newFolder.isEnabled }, "a lista volta a aceitar pastas")
        capture(app, "organizacao-recomecada")
    }

    /// O coração da barra de ferramentas faz a seção "Favoritos" aparecer na barra lateral com o mural da aba.
    @MainActor
    func testFavoriteFromToolbarShowsFavoritesSection() throws {
        let app = launch()
        let favorites = app.descendants(matching: .any)["sidebar-section-favorites"].firstMatch
        XCTAssertFalse(favorites.exists, "sem favoritos, a seção não aparece")
        let heart = app.buttons["toolbar-favorite"].firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { heart.isEnabled })
        heart.click()
        XCTAssertTrue(favorites.waitForExistence(timeout: 5), "favoritar faz a seção aparecer")
        XCTAssertEqual(favorites.value as? String, "1 mural")
        heart.click()
        XCTAssertTrue(favorites.waitForNonExistence(timeout: 5), "desfavoritar a tira de novo")
    }

    /// A galeria liga pela casa da barra, troca para lista, abre um mural por clique e volta pela casa com o mural aberto.
    @MainActor
    func testGalleryOpensBoardsAndComesBack() throws {
        let app = launch()
        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        XCTAssertFalse(gallery.exists, "com uma aba aberta, o mural ocupa a área principal")
        let home = app.descendants(matching: .any)["toolbar-home"].firstMatch
        let list = app.descendants(matching: .any)["gallery-list"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 5), "com o mural na frente, a casa fica na barra da janela")

        home.click()
        XCTAssertTrue(gallery.waitForExistence(timeout: 5), "a casa mostra a galeria")
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForNonExistence(timeout: 5), "a galeria entra no lugar do mural")
        let title = app.descendants(matching: .any)["gallery-title"].firstMatch
        XCTAssertEqual(title.label, "Todos os murais")
        let draftCell = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'gallery-board-' AND label == %@", "Rascunho de exemplo")
        ).firstMatch
        XCTAssertTrue(draftCell.waitForExistence(timeout: 5), "o rascunho aparece na galeria")
        capture(app, "galeria-grade")

        XCTAssertTrue(list.waitForExistence(timeout: 5), "na galeria, grade e lista voltam à barra")
        // O formato da galeria é guardado nas preferências reais do app: volta ao que estava em qualquer desfecho.
        let foundList = (list.value as? Int) == 1 || (list.value as? String) == "1"
        addTeardownBlock { @MainActor in Self.restoreGalleryFormat(list: foundList, in: app) }
        // A casa abre no último formato guardado (outro teste pode ter deixado lista): parte sempre da grade.
        if foundList {
            app.descendants(matching: .any)["gallery-grid"].firstMatch.click()
            XCTAssertTrue(wait { (list.value as? Int) == 0 || (list.value as? String) == "0" }, "a grade desliga a lista")
        }
        list.click()
        XCTAssertTrue(wait { (list.value as? Int) == 1 || (list.value as? String) == "1" }, "o botão de lista fica ligado")
        XCTAssertTrue(gallery.exists, "trocar o formato mantém a galeria")
        capture(app, "galeria-lista")

        draftCell.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o clique abre o mural")
        XCTAssertFalse(gallery.exists)

        home.click()
        XCTAssertTrue(gallery.waitForExistence(timeout: 5), "a galeria volta com o mural aberto numa aba")
        XCTAssertTrue(list.waitForExistence(timeout: 5), "na galeria, grade e lista voltam à barra")
        list.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "desligar volta ao mural da aba")
    }

    /// Com a galeria na frente o mural da aba está escondido: favorito, informações, compartilhar e desfazer ficam
    /// desabilitados, e ⌘W fecha a galeria (volta ao mural) em vez de fechar a aba escondida.
    @MainActor
    func testGalleryDisablesBoardCommands() throws {
        let app = launch()
        let favorite = app.descendants(matching: .any)["toolbar-favorite"].firstMatch
        let info = app.descendants(matching: .any)["toolbar-info"].firstMatch
        let share = app.descendants(matching: .any)["toolbar-share"].firstMatch
        XCTAssertTrue(wait { favorite.isEnabled }, "com o mural à vista, o favorito está habilitado")
        XCTAssertTrue(wait { info.isEnabled }, "com o mural à vista, as informações estão habilitadas")

        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { !favorite.isEnabled }, "com a galeria na frente, o favorito fica desabilitado")
        XCTAssertFalse(info.isEnabled, "e as informações também")
        if share.exists { XCTAssertFalse(share.isEnabled, "e o compartilhar/exportar também") }
        let undo = app.descendants(matching: .any)["toolbar-undo"].firstMatch
        if undo.exists { XCTAssertFalse(undo.isEnabled, "e o desfazer também") }

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(gallery.waitForNonExistence(timeout: 5), "⌘W fecha a galeria")
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "e volta ao mural, que continua aberto")
        XCTAssertTrue(wait { favorite.isEnabled }, "de volta ao mural, o favorito está habilitado")
    }

    /// Com 40 murais, as setas andam pela seleção e a galeria rola até ela: o mural destacado nunca fica fora da tela.
    @MainActor
    func testGalleryArrowKeysKeepSelectionVisible() throws {
        let app = XCUIApplication()
        app.terminate()
        // Os pares vêm antes de "-uiTesting": depois dele, o macOS os leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "40", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 15), "sem abas, a galeria ocupa a área principal")
        let list = app.descendants(matching: .any)["gallery-list"].firstMatch
        // O formato da galeria é guardado nas preferências reais do app: volta ao que estava em qualquer desfecho.
        let foundList = list.waitForExistence(timeout: 5) && ((list.value as? Int) == 1 || (list.value as? String) == "1")
        addTeardownBlock { @MainActor in Self.restoreGalleryFormat(list: foundList, in: app) }
        list.click()
        let cells = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gallery-board-'"))
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 10))
        // Todos os 40 murais criados pelo argumento de lançamento estão na galeria (a lista é preguiçosa: confere pelo nome de um).
        let seeded = cells.matching(NSPredicate(format: "label BEGINSWITH 'Mural '")).firstMatch
        XCTAssertTrue(seeded.waitForExistence(timeout: 10), "a galeria lista os murais criados por -uiTestingBoards")

        for step in 1...30 {
            app.typeKey(.downArrow, modifierFlags: [])
            let selected = cells.matching(NSPredicate(format: "selected == true")).firstMatch
            XCTAssertTrue(
                wait { selected.exists && selected.isHittable }, "depois de \(step) setas, o mural destacado está à vista")
        }
        capture(app, "galeria-setas")
    }

    /// A barra com os botões novos (casa, galeria e pasta de murais) cabe na janela padrão de 1240 pt sem mandar a faixa de abas,
    /// o "+" nem o coração ao transbordo. A captura fica anexada para conferir o espaço entre a faixa e os grupos.
    @MainActor
    func testToolbarFitsAtDefaultWidth() throws {
        let app = launch()
        let window = app.windows.firstMatch
        func assertVisible(_ ids: [String]) {
            for id in ids {
                XCTAssertTrue(
                    app.descendants(matching: .any)[id].firstMatch.isHittable, "\(id) à mostra a \(window.frame.width) pt")
            }
        }
        // Com o mural na frente a casa toma o lugar de grade e lista.
        assertVisible(["new-board-button", "sidebar-new-folder", "toolbar-home", "toolbar-favorite"])
        XCTAssertTrue(app.buttons.matching(identifier: "board-tab").firstMatch.isHittable, "a faixa de abas à mostra")
        XCTAssertFalse(app.buttons["toolbar-text-editor"].exists)
        capture(app, "toolbar-1240")

        app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
        XCTAssertTrue(app.descendants(matching: .any)["board-gallery"].firstMatch.waitForExistence(timeout: 5))
        assertVisible(["new-board-button", "sidebar-new-folder", "gallery-grid", "gallery-list"])
        capture(app, "toolbar-1240-galeria")
    }

    /// O chevron da linha abre o resumo do mural por tipo de cartão, com a contagem de cada um.
    @MainActor
    func testSidebarRowShowsBoardSummary() throws {
        let app = launch()
        let row = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.hover()
        let expand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-row-expand-'")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 5), "a linha tem o chevron do resumo")
        expand.click()
        let notes = app.descendants(matching: .any)["sidebar-summary-text"].firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 5), "o resumo mostra a pílula das notas")
        XCTAssertEqual(notes.label, "8 notas", "a pílula diz a contagem em frase, como a janela de informações")
        XCTAssertEqual(expand.value as? String, "Expandido")
        capture(app, "sidebar-resumo")
        expand.click()
        XCTAssertTrue(notes.waitForNonExistence(timeout: 5), "o chevron fecha o resumo")
    }

    /// Um pacote de mural com o manifesto estragado (semente `-uiTestingUnreadableBoard`) acende o aviso "1 mural não pôde ser
    /// lido" na galeria; o botão abre a lista com o nome do pacote e o "OK" a fecha.
    @MainActor
    func testGalleryShowsUnreadableBoardNotice() throws {
        let app = launch(extraArguments: ["-uiTestingUnreadableBoard"])
        app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 20), "a casa mostra a galeria")
        // A barra lateral tem um botão igual: o da galeria é o que fica dentro dela.
        let notice = gallery.buttons["1 mural não pôde ser lido"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "o pacote estragado acende o aviso da galeria")
        notice.click()
        // A mensagem de um alerta do macOS chega ao teste como texto com valor, sem rótulo.
        let detail = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "0000000000AA.mural", "0000000000AA.mural"))
            .firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "o aviso lista o pacote ilegível")
        let ok = app.buttons["OK"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5))
        ok.click()
        XCTAssertTrue(ok.waitForNonExistence(timeout: 5), "o OK fecha o aviso")
        XCTAssertTrue(notice.exists, "o botão da galeria continua")
    }
}
