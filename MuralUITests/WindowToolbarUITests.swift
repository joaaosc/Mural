import XCTest

/// A barra da janela, montada em AppKit como a do Safari: a faixa de abas é elástica (ocupa o espaço livre e acompanha a
/// janela), a barra é uma faixa só sobre a janela inteira e os botões não mudam quando a barra lateral abre ou fecha.
final class WindowToolbarUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre a cópia de teste numa janela de `width` pt e abre o rascunho de exemplo, para haver uma aba. `extra` leva pares de
    /// preferência, como `-appAppearance dark`.
    @MainActor
    private func launch(width: Int, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par de preferência vem antes de `-uiTesting`, como nas outras classes.
        app.launchArguments =
            ["-ApplePersistenceIgnoreState", "YES"] + extra + ["-uiTestingWindowWidth", "\(width)", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize(width: CGFloat(width))
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho abre no mural")
        return app
    }

    private struct ToolbarState {
        /// Quadro da faixa de abas, em pontos da tela.
        var strip: CGRect
        /// Botões da barra à mostra (fora do menu de transbordo), pelo identificador ou, sem ele, pelo rótulo.
        var buttons: [String: CGRect]
    }

    @MainActor
    private func state(of app: XCUIApplication) -> ToolbarState {
        let strip = app.descendants(matching: .any)["board-tab-strip"].firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "a faixa de abas existe")
        var buttons: [String: CGRect] = [:]
        // Botões e menus da barra (o zoom e o compartilhar/exportar são menus), fora as abas e o menu de transbordo.
        let toolbar = app.toolbars.firstMatch
        let controls =
            toolbar.buttons.allElementsBoundByIndex + toolbar.menuButtons.allElementsBoundByIndex
            + toolbar.popUpButtons.allElementsBoundByIndex
        for control in controls where control.isHittable {
            let key = control.identifier.isEmpty ? control.label : control.identifier
            guard key != "board-tab", !key.hasPrefix("Fechar aba"), key != "more toolbar items" else { continue }
            buttons[key] = control.frame
        }
        return ToolbarState(strip: strip.frame, buttons: buttons)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ state: ToolbarState, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let lines = state.buttons.sorted { $0.value.minX < $1.value.minX }
            .map { "\($0.key): x=\(Int($0.value.minX)) w=\(Int($0.value.width)) h=\(Int($0.value.height)) midY=\($0.value.midY)" }
        let text = XCTAttachment(string: "faixa: \(state.strip)\n" + lines.joined(separator: "\n"))
        text.name = name + "-quadros"
        text.lifetime = .keepAlways
        add(text)
    }

    /// Nas larguras 1240 e 1024: com a lista aberta o botão da lista encosta na borda dela e todo o resto começa depois; com a
    /// lista fechada o botão fica logo depois dos semáforos. Os controles são os mesmos nos dois estados, ficam na mesma linha
    /// e nada vai ao menu de transbordo a 1240 pt.
    @MainActor
    func testToolbarFollowsTheSidebarEdge() throws {
        for width in [1240, 1024] {
            let app = launch(width: width)
            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, CGFloat(width), accuracy: 2, "a janela abre na largura pedida")
            // A lista de 280 pt (`SidebarEdgeMetrics.sidebarExtent`) mais 1, como a de 240 media 241.
            let edge = window.frame.minX + 281

            let open = state(of: app)
            attach(app, open, "barra-\(width)-aberta")
            let openButton = try XCTUnwrap(open.buttons["murals-sidebar-button"], "o botão da lista existe, aberta")
            XCTAssertGreaterThanOrEqual(openButton.maxX, edge - 16, "o botão encosta na borda da lista a \(width) pt")
            // 1 pt de folga: quadros com fração de ponto não são regressão.
            XCTAssertLessThanOrEqual(openButton.maxX, edge + 1, "o botão não invade a lista a \(width) pt")
            for (key, frame) in open.buttons where key != "murals-sidebar-button" {
                XCTAssertGreaterThanOrEqual(frame.minX, edge - 1, "\(key) começa depois da borda a \(width) pt")
            }
            XCTAssertGreaterThanOrEqual(open.strip.minX, edge - 1, "a faixa de abas começa depois da borda a \(width) pt")

            app.typeKey("s", modifierFlags: [.command, .control])
            let sidebarSearch = app.descendants(matching: .any)["sidebar-search"].firstMatch
            XCTAssertTrue(sidebarSearch.waitForNonExistence(timeout: 5), "⌃⌘S fecha a barra lateral")
            let closed = state(of: app)
            attach(app, closed, "barra-\(width)-fechada")

            let closedButton = try XCTUnwrap(closed.buttons["murals-sidebar-button"], "o botão da lista existe, fechada")
            let green = window.buttons[XCUIIdentifierFullScreenWindow]
            XCTAssertTrue(green.exists, "o botão verde existe")
            let distance = closedButton.minX - green.frame.maxX
            XCTAssertTrue((4...24).contains(distance), "botão da lista a \(distance) pt do botão verde, esperado de 4 a 24")

            XCTAssertEqual(
                Set(open.buttons.keys), Set(closed.buttons.keys),
                "os mesmos controles com a barra lateral aberta e fechada a \(width) pt")
            let growth = closed.strip.width - open.strip.width
            XCTAssertTrue((80...180).contains(growth), "a faixa cresce \(growth) pt ao fechar a lista, esperado de 80 a 180")
            if width == 1240 {
                XCTAssertFalse(
                    app.toolbars.firstMatch.popUpButtons["more toolbar items"].isHittable,
                    "a 1240 pt nada fica no menu de transbordo")
            }
            // Os glifos ficam na mesma linha: todos os controles com o mesmo centro vertical.
            for state in [open, closed] {
                let centers = state.buttons.values.map(\.midY) + [state.strip.midY]
                if let top = centers.max(), let bottom = centers.min() {
                    XCTAssertLessThanOrEqual(top - bottom, 1, "controles alinhados na vertical a \(width) pt")
                }
            }
            // O grupo da esquerda (histórico) vem antes da faixa e o da direita (galeria, criar) depois.
            for key in ["toolbar-undo", "toolbar-redo"] {
                if let frame = closed.buttons[key] {
                    XCTAssertLessThan(frame.maxX, closed.strip.minX, "\(key) antes da faixa a \(width) pt")
                }
            }
            for key in ["new-board-button", "gallery-grid"] {
                if let frame = closed.buttons[key] {
                    XCTAssertGreaterThan(frame.minX, closed.strip.maxX, "\(key) depois da faixa a \(width) pt")
                }
            }
            app.terminate()
        }
    }

    /// A ordem padrão em seis grupos (lista | histórico | zoom, tema, editor, favorito | abas | informação e compartilhar |
    /// casa, painel, criar): a 1240 pt todos os botões à mostra, da esquerda para a direita, com a faixa de abas entre o favorito
    /// e as informações; a 1024 pt o transbordo só leva o fim da barra (nunca deixa um item sumido antes de outro à mostra).
    @MainActor
    func testToolbarKeepsTheGroupedOrder() throws {
        let order = [
            "murals-sidebar-button", "toolbar-undo", "toolbar-redo", "toolbar-theme", "toolbar-favorite",
            "toolbar-info", "toolbar-home", "toolbar-panel", "sidebar-new-folder", "new-board-button",
        ]
        let wide = launch(width: 1240)
        let full = state(of: wide)
        XCTAssertNil(full.buttons["toolbar-text-editor"])
        var previous = -CGFloat.infinity
        for key in order {
            let frame = try XCTUnwrap(full.buttons[key], "\(key) está na barra a 1240 pt")
            XCTAssertGreaterThan(frame.minX, previous, "\(key) vem depois do anterior na ordem dos grupos")
            previous = frame.minX
        }
        let favorite = try XCTUnwrap(full.buttons["toolbar-favorite"])
        let info = try XCTUnwrap(full.buttons["toolbar-info"])
        XCTAssertGreaterThan(full.strip.minX, favorite.maxX, "a faixa de abas vem depois do favorito")
        XCTAssertLessThan(full.strip.maxX, info.minX, "a faixa de abas vem antes das informações")
        wide.terminate()

        let narrow = launch(width: 1024)
        let shown = state(of: narrow)
        attach(narrow, shown, "barra-agrupada-1024")
        var missing: String?
        for key in order {
            if shown.buttons[key] == nil {
                missing = missing ?? key
            } else if let missing {
                XCTFail("\(key) está à mostra a 1024 pt, mas \(missing), antes dele, foi para o transbordo")
            }
        }
        narrow.terminate()
    }

    /// O teclado está no elemento: só a descrição de depuração mostra isso (linha `Attributes:`), não há propriedade pública.
    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        element.debugDescription.split(separator: "\n").first { $0.contains("Attributes:") }?.contains("Keyboard Focused") ?? false
    }

    /// Com "Acesso total pelo teclado" o Tab que sai do campo de busca passa pela seta de um cabeçalho de seção e chega a uma
    /// linha de mural; na seta, → expande ou ← recolhe.
    /// Sem a opção ligada o Tab não passa por botões, e o teste se pula.
    @MainActor
    func testSectionHeaderIsReachableByKeyboard() throws {
        try XCTSkipUnless(
            UserDefaults.standard.integer(forKey: "AppleKeyboardUIMode") >= 2, "exige Acesso total pelo teclado ligado")
        let app = launch(width: 1240)
        let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sidebar-section-toggle-")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "a lista tem um cabeçalho de seção")
        let row = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        // Parte do campo de busca, a entrada da lista: com o mural aberto o ciclo inteiro passa pelos botões da barra e pelos
        // cartões (bem mais de 20 paradas), e a ordem entre a barra lateral e o mural não é o que este teste prova.
        let field = app.textFields["sidebar-search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a barra lateral tem o campo de busca")
        field.click()
        var sawToggle = false
        var reachedRow = false
        for _ in 0..<8 where !reachedRow {
            app.typeKey(.tab, modifierFlags: [])
            sawToggle = sawToggle || hasKeyboardFocus(toggle)
            reachedRow = hasKeyboardFocus(row)
        }
        XCTAssertTrue(sawToggle, "o Tab que sai do campo de busca chega à seta do cabeçalho")
        XCTAssertTrue(reachedRow, "o Tab chega a uma linha de mural")
        var reached = false
        for _ in 0..<8 where !reached {
            app.typeKey(.tab, modifierFlags: .shift)
            reached = hasKeyboardFocus(toggle)
        }
        XCTAssertTrue(reached, "o Shift-Tab volta à seta do cabeçalho")
        let before = toggle.value as? String
        app.typeKey(before == "Expandida" ? .leftArrow : .rightArrow, modifierFlags: [])
        let flipped = NSPredicate(format: "value != %@", before ?? "")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: flipped, object: toggle)], timeout: 5), .completed,
            "a seta do teclado expande ou recolhe a seção")
        app.terminate()
    }

    /// Com o mural aberto a casa toma o lugar de grade e lista; ela leva à galeria (onde grade e lista voltam e a casa some), e
    /// clicar na barra lateral no mesmo mural que já está aberto sai da galeria e volta ao mural.
    @MainActor
    func testHomeReplacesGalleryButtonsAndSameBoardLeavesGallery() throws {
        let app = launch(width: 1240)
        let home = app.buttons["toolbar-home"].firstMatch
        let grid = app.descendants(matching: .any)["gallery-grid"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 5), "com o mural aberto a casa aparece")
        XCTAssertFalse(grid.exists, "e a grade some")
        XCTAssertEqual(home.label, "Todos os Murais")

        home.click()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "na galeria a grade volta")
        XCTAssertFalse(home.exists, "e a casa some")

        // Clicar no mesmo mural na barra lateral fecha a galeria.
        app.descendants(matching: .any)["welcome-draft-entry"].firstMatch.click()
        XCTAssertTrue(home.waitForExistence(timeout: 5), "de volta ao mural a casa reaparece")
        XCTAssertFalse(grid.exists)
        app.terminate()
    }

    /// O mesmo, com um mural salvo aberto e a galeria ligada pelo botão de grade: clicar de novo na linha dele, na seção
    /// "Murais abertos" ou na lista geral, volta ao mural.
    @MainActor
    func testSavedBoardRowLeavesGalleryWhenAlreadyOpen() throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "3", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        let rows = app.buttons.matching(NSPredicate(format: "label == 'Mural 01'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        rows.firstMatch.click()
        let home = app.buttons["toolbar-home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "com o mural aberto a casa aparece")

        app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
        let grid = app.descendants(matching: .any)["gallery-grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let sidebarRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-board-entry-' AND label == 'Mural 01'"))
        XCTAssertGreaterThan(sidebarRows.count, 0)
        // Uma linha por seção em que o mural aparece; cada passo busca as linhas de novo, porque a lista muda a cada clique.
        var index = 0
        while index < sidebarRows.count {
            let row = sidebarRows.element(boundBy: index)
            index += 1
            guard row.isHittable else { continue }
            row.click()
            XCTAssertTrue(home.waitForExistence(timeout: 5), "a linha \(index - 1) fecha a galeria")
            app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
            XCTAssertTrue(grid.waitForExistence(timeout: 5))
        }
        app.terminate()
    }

    /// Com a galeria na frente e a linha do mural aberto expandida, clicar no resumo (e não só no nome) abre o mural.
    @MainActor
    func testClickingExpandedSummaryLeavesGallery() throws {
        let app = launch(width: 1240)
        let home = app.buttons["toolbar-home"].firstMatch
        home.click()
        let grid = app.descendants(matching: .any)["gallery-grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))

        let row = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        row.hover()
        let expand = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar-row-expand-'")).firstMatch
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.click()
        let summary = app.descendants(matching: .any)["sidebar-summary-text"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "o resumo está à mostra")

        summary.click()
        XCTAssertTrue(home.waitForExistence(timeout: 5), "clicar no resumo fecha a galeria")
        XCTAssertFalse(grid.exists)
        XCTAssertTrue(app.buttons.matching(identifier: "board-tab").firstMatch.exists, "e a aba continua a mesma, uma só")
        XCTAssertEqual(app.buttons.matching(identifier: "board-tab").count, 1)
        app.terminate()
    }

    /// Abre `count` murais de teste (um clique em cada linha) numa janela de `width` pt, com argumentos extras de aparência.
    @MainActor
    private func launchBoards(_ names: [String], width: Int? = nil, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        var arguments = ["-ApplePersistenceIgnoreState", "YES"] + extra + ["-uiTestingBoards", "6"]
        if let width { arguments += ["-uiTestingWindowWidth", "\(width)"] }
        app.launchArguments = arguments + ["-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize(width: width.map { CGFloat($0) })
        for name in names {
            let row = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH 'saved-board-entry-'", name))
                .firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "linha de \(name) na barra lateral")
            row.click()
        }
        return app
    }

    @MainActor
    private func attachWindow(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Com uma aba só o vidro já destaca a aba; com duas, trocar de aba pelo clique funciona (a aba é elemento de
    /// acessibilidade por fora do vidro). As capturas anexadas, no claro e no escuro, servem para ver o vidro.
    @MainActor
    func testTabStripKeepsTabsAccessibleWithGlass() throws {
        let app = launchBoards(["Mural 01"])
        let tabs = app.descendants(matching: .any).matching(identifier: "board-tab")
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 1)
        attachWindow(app, "vidro-1-aba-claro")
        app.buttons.matching(NSPredicate(format: "label == 'Mural 02'")).firstMatch.click()
        XCTAssertEqual(tabs.count, 2)
        let first = tabs.element(boundBy: 0)
        XCTAssertEqual(first.label, "Mural 01")
        // Com o vidro unido entre as abas, todas expunham o quadro da selecionada e o clique caía nela.
        XCTAssertLessThanOrEqual(
            first.frame.maxX, tabs.element(boundBy: 1).frame.minX, "cada aba tem o próprio quadro, lado a lado")
        first.click()
        XCTAssertTrue(first.isSelected, "o clique seleciona a aba")
        attachWindow(app, "vidro-2-abas-claro")
        app.terminate()
    }

    /// O mesmo no escuro, sem tocar na preferência do app: nos testes ela mora num domínio próprio e o argumento a sobrepõe só neste processo.
    @MainActor
    func testTabStripGlassInDarkAppearance() throws {
        let app = launchBoards(["Mural 01"], extra: ["-appAppearance", "dark"])
        XCTAssertTrue(app.descendants(matching: .any)["board-tab"].firstMatch.waitForExistence(timeout: 5))
        attachWindow(app, "vidro-1-aba-escuro")
        app.buttons.matching(NSPredicate(format: "label == 'Mural 02'")).firstMatch.click()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "board-tab").count, 2)
        attachWindow(app, "vidro-2-abas-escuro")
        app.terminate()
    }

    /// A lista de murais com as linhas se dissolvendo sob o bloco do alto (barra, seletor e busca) e sob o rodapé continua em uso de
    /// verdade: o seletor troca de modo, a busca recebe texto e mostra resultados, e o botão de Ajustes do rodapé abre os Ajustes. As
    /// capturas da janela, no claro, no escuro e no modo Desenhar, servem para ver o vidro único e o esmaecimento.
    @MainActor
    func testSidebarFadeKeepsControlsInUse() throws {
        for (extra, name) in [([String](), "lista-esmaecida-claro"), (["-appAppearance", "dark"], "lista-esmaecida-escuro")] {
            let app = launch(width: 1240, extra: extra)
            XCTAssertTrue(element("sidebar-quit", in: app).waitForExistence(timeout: 5), "Encerrar existe no rodapé")
            // Clique por coordenada, no meio do quadro do botão: `isHittable` dá falso para os botões do rodapé, com ou sem fundo
            // por baixo (medido em 09/11). Em 10/11 a sonda mostrou que o quadro (14 × 14 pt) e a posição na captura estão certos e que
            // o mesmo vale para QUALQUER elemento a menos de ~25 pt da borda de baixo da janela (a contagem de murais e a barra de
            // rolagem do mural, fora da lista), enquanto um botão 38 pt acima é clicável: não é do botão nem do `safeAreaBar`, e sim
            // da faixa de baixo da janela no executor. O que se prova é o clique chegar ao botão no lugar em que ele aparece.
            let settings = element("sidebar-settings", in: app)
            XCTAssertTrue(settings.waitForExistence(timeout: 5), "Ajustes existe no rodapé")
            settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
            let settingsControl = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings-")).firstMatch
            XCTAssertTrue(settingsControl.waitForExistence(timeout: 5), "o botão do rodapé abre os Ajustes")
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(settingsControl.waitForNonExistence(timeout: 5), "⌘W fecha os Ajustes")
            attachWindow(app, name)

            // O seletor é um grupo de segmentos: usa-se o segmento, e o painel de tinta aparece e some com o modo.
            openSidebarMode("Desenhar", in: app)
            XCTAssertTrue(element("ink-panel", in: app).waitForExistence(timeout: 5), "o modo Desenhar mostra o painel de tinta")
            if extra.isEmpty { attachWindow(app, "lista-esmaecida-desenhar") }
            openSidebarMode("Murais", in: app)
            XCTAssertTrue(element("ink-panel", in: app).waitForNonExistence(timeout: 5), "voltar a Murais tira o painel de tinta")

            // A busca recebe o texto e mostra resultados; limpar traz a lista de volta.
            let field = app.textFields["sidebar-search"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "a busca existe de novo no modo Murais")
            field.click()
            field.typeText("Chairs")
            XCTAssertTrue(element("search-summary", in: app).waitForExistence(timeout: 20), "a busca mostra os resultados")
            element("sidebar-search-clear", in: app).click()
            XCTAssertTrue(element("search-summary", in: app).waitForNonExistence(timeout: 5), "limpar a busca volta à lista")
            app.terminate()
        }
    }

    /// O botão de apoio ao desenvolvedor fica no rodapé da barra lateral ao lado dos Ajustes, abre a folha de apoio com o preço e
    /// os Ajustes exibem a seção correspondente.
    @MainActor
    func testDeveloperTipButtonInSidebarAndSettings() throws {
        let app = launch(width: 1240, extra: ["-settingsTab", "general"])
        let tip = element("sidebar-tip", in: app)
        let settings = element("sidebar-settings", in: app)
        XCTAssertTrue(tip.waitForExistence(timeout: 5), "botão de apoio existe no rodapé da barra lateral")
        XCTAssertTrue(settings.waitForExistence(timeout: 5), "botão de Ajustes existe no rodapé da barra lateral")
        XCTAssertLessThan(tip.frame.midX, settings.frame.midX, "o botão de apoio fica ao lado esquerdo dos Ajustes")

        tip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        let sheetButton = element("tip-sheet-button", in: app)
        XCTAssertTrue(sheetButton.waitForExistence(timeout: 5), "a folha de apoio abre com o botão de contribuição")
        let close = element("tip-sheet-close", in: app)
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.click()
        XCTAssertTrue(sheetButton.waitForNonExistence(timeout: 5), "Fechar encerra a folha de apoio")

        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        let settingsTipButton = element("settings-tip-button", in: app)
        XCTAssertTrue(settingsTipButton.waitForExistence(timeout: 5), "os Ajustes exibem o botão de apoio ao desenvolvedor")
        app.typeKey("w", modifierFlags: .command)
        app.terminate()
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// Troca o modo da barra lateral ("Murais" ou "Desenhar"). Os segmentos do `Picker` segmentado saem com o nome do símbolo como
    /// identificador, então o segmento é achado pelo rótulo (o mesmo padrão de `DrawingUITests`).
    @MainActor
    private func openSidebarMode(_ name: String, in app: XCUIApplication) {
        let label = NSPredicate(format: "label == %@", name)
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "o seletor da barra lateral tem o segmento \(name)")
        segment.click()
    }

    /// Abas demais para uma janela estreita (800 pt: abaixo de 761 a barra lateral não cabe com um mural aberto e os murais não se abrem pela lista): a faixa rola e a aba selecionada fica à mostra depois de trocar de aba.
    @MainActor
    func testSelectedTabStaysVisibleInNarrowWindow() throws {
        let names = (1...6).map { "Mural 0\($0)" }
        let app = launchBoards(names, width: 800)
        let tabs = app.descendants(matching: .any).matching(identifier: "board-tab")
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 6)
        let strip = app.descendants(matching: .any)["board-tab-strip"].firstMatch.frame
        // Troca de aba pelo teclado (⌃⇧⇥ e ⌃⇥), que não depende de a aba estar à vista: a selecionada tem de ser trazida para a
        // faixa, do último ao primeiro mural e de volta.
        let order = Array(1...6).reversed() + Array(2...6)
        for (step, number) in order.enumerated() {
            if step > 0 {
                app.typeKey(.tab, modifierFlags: step < 6 ? [.control, .shift] : [.control])
            }
            let tab = tabs.matching(NSPredicate(format: "label == %@", "Mural 0\(number)")).firstMatch
            let inside = { strip.insetBy(dx: -1, dy: -1).contains(tab.frame.insetBy(dx: 4, dy: 0)) }
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline, !inside() {
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            XCTAssertTrue(tab.isSelected, "Mural 0\(number) é a aba selecionada")
            XCTAssertTrue(inside(), "Mural 0\(number) fica na faixa")
        }
        attachWindow(app, "vidro-abas-demais")
        app.terminate()
    }
}
