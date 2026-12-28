import AppKit
import XCTest

/// Roteiro de capturas das telas principais, no claro e no escuro, para uma revisão visual feita por outra pessoa. Cada parada
/// espera a tela chegar, anexa a captura SÓ da janela certa (`tour-<claro|escuro>-<NN>-<tela>`) e volta a um estado conhecido
/// antes da próxima: uma parada que falha registra o defeito (e anexa o que houver, com o sufixo `-FALHOU`), sem derrubar as demais.
///
/// Só roda com `TEST_RUNNER_MURAL_TOUR=1` (sem a variável cada teste se pula, e a suíte normal não fica mais lenta):
/// `TEST_RUNNER_MURAL_TOUR=1 scripts/ui-tests.sh MuralUITests/VisualTourUITests`. Usa as preferências reais do app: tema, formato da
/// galeria, duas páginas do PDF e escala do texto voltam ao valor de antes (na parada e, de reserva, em `addTeardownBlock`).
final class VisualTourUITests: XCTestCase {
    override func setUpWithError() throws {
        // Uma parada que falha registra o defeito e o roteiro segue para as outras.
        continueAfterFailure = true
    }

    @MainActor
    func testTourLight() throws {
        try runTour(dark: false)
    }

    /// `-appAppearance` vale só neste processo (nos testes a preferência mora num domínio próprio): não mexe na do app.
    @MainActor
    func testTourDark() throws {
        try runTour(dark: true)
    }

    @MainActor
    private func runTour(dark: Bool) throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_TOUR"] == "1",
            "roteiro de capturas: rode com TEST_RUNNER_MURAL_TOUR=1"
        )
        Tour(test: self, dark: dark).run()
    }
}

/// Uma parada não alcançável por defeito do mural de teste (app não instalado, por exemplo): vira nota, não falha.
private struct TourSkip: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

/// Uma parada que não chegou à tela esperada.
private struct TourFailure: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

/// Preferências reais do app que o roteiro muda e que precisam voltar ao que eram.
private enum ChangedPreference {
    case theme, twoPages, textScale, galleryFormat
}

/// O que desfazer depois de uma parada (e de captura feita): modo da lista, busca, folha aberta ou preferência real do app.
private enum Undo {
    case nothing, sidebarMode, searchField, textScale, twoPages, theme, galleryFormat
    /// Fecha com Esc o que tem este identificador (folha, popover).
    case escape(String)
}

@MainActor
private final class Tour {
    let test: XCTestCase
    let app = XCUIApplication()
    let dark: Bool
    private var tag: String { dark ? "escuro" : "claro" }

    /// O que o roteiro mudou e ainda não devolveu. A reserva em `addTeardownBlock` só age sobre o que sobrou.
    private var pending: Set<ChangedPreference> = []
    private var galleryWasList = false
    private var twoPagesWasOn = false
    private var textScaleBefore: Int?
    private var summary: [String] = []

    init(test: XCTestCase, dark: Bool) {
        self.test = test
        self.dark = dark
    }

    // MARK: Roteiro

    func run() {
        // Parte 1: mural de exemplo, sem murais extras.
        launch()
        stop(1, "lista-aberta", reset: false) {
            try openExample()
            try wait("a lista de murais à mostra") { element("sidebar-search").exists }
        }
        stop(2, "lista-fechada", reset: false) {
            try setSidebar(open: false)
            settle(app.buttons["The Cottage"].firstMatch)
        }
        stop(4, "lista-desenhar", reset: false, undo: .sidebarMode) {
            try setSidebar(open: true)
            try chooseSidebarMode("Desenhar")
            settle(try appear("ink-panel", timeout: 5))
        }
        stop(35, "lista-sugestoes", reset: false) {
            try setSidebar(open: true)
            let field = app.textFields["sidebar-search"].firstMatch
            guard field.waitForExistence(timeout: 5) else { throw TourFailure("a busca da lista não existe no modo Murais") }
            field.click()
            // Com o campo em foco e vazio, as sugestões ficam acima da lista de murais.
            let suggestion = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'search-suggestion-'")).firstMatch
            guard suggestion.waitForExistence(timeout: 5) else { throw TourFailure("as sugestões da busca não apareceram") }
            settle(suggestion)
        }
        stop(5, "lista-busca", reset: false, undo: .searchField) {
            try setSidebar(open: true)
            let field = app.textFields["sidebar-search"].firstMatch
            guard field.waitForExistence(timeout: 5) else { throw TourFailure("a busca da lista não existe no modo Murais") }
            field.click()
            field.typeText("Chairs")
            settle(try appear("search-summary", timeout: 25))
        }
        stop(8, "pasta-aberta") {
            try onBoard()
            let folder = app.buttons["The Cottage"].firstMatch
            // O clique no mesmo instante em que o ponteiro chega à pasta pode se perder enquanto a prévia dela abre.
            folder.hover()
            pause(0.3)
            folder.click()
            let inside = app.buttons["Meeting Notes – Andrea and Jasmine"].firstMatch
            guard app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5), inside.waitForExistence(timeout: 5) else {
                throw TourFailure("a pasta não abriu por cima do mural")
            }
            settle(inside)
        }
        stop(16, "selecao") {
            try onBoard()
            let first = app.buttons["Design Philosophy"].firstMatch
            let second = app.buttons["Alpha"].firstMatch
            guard first.waitForExistence(timeout: 10), second.exists else { throw TourFailure("faltam os cartões de exemplo") }
            XCUIElement.perform(withKeyModifiers: .command) {
                first.click()
                second.click()
            }
            let bar = try appear("selection-bar", timeout: 5)
            try wait("os dois cartões marcados") { first.isSelected && second.isSelected }
            settle(bar)
        }
        stop(17, "apps-popover", undo: .escape("create-app-maps")) {
            try onBoard()
            try press("create-apps-button")
            settle(try appear("create-app-maps", timeout: 5))
        }
        appSheetStop(18, "folha-lugares", field: "place-search-field") { try openAppSource("maps") }
        appSheetStop(19, "folha-atalhos", field: "shortcut-picker-search") { try openAppSource("shortcuts") }
        // A folha do Gravador não tem campo de busca: o botão do rodapé prova que ela chegou.
        appSheetStop(20, "folha-gravador", field: "voice-memo-choose", focuses: false) { try openAppSource("voiceMemos") }
        appSheetStop(21, "folha-calendario", field: "calendar-picker-search") { try press("create-calendar-button") }
        appSheetStop(22, "folha-lembretes", field: "reminder-picker-search") { try press("Lembretes…") }
        stop(23, "tema-popover", undo: .escape("theme-warm")) {
            try onBoard()
            try press("toolbar-theme")
            settle(try appear("theme-warm", timeout: 5))
        }
        stop(9, "nota-longa", reset: false) {
            try onBoard()
            try press("Nota")
            app.typeText("Coluna larga")
            app.typeKey(.return, modifierFlags: [])
            guard app.textViews["Texto da nota em Markdown"].waitForExistence(timeout: 5) else {
                throw TourFailure("o foco não foi para o corpo da nota")
            }
            let paragraph =
                "Uma página de leitura que acompanha a largura da janela deixa as linhas mais longas em telas grandes, "
                + "sem passar do limite confortável para os olhos. "
            app.typeText(paragraph + paragraph + "\n\n" + paragraph + paragraph + paragraph + "\n\n" + paragraph)
            app.typeKey(.return, modifierFlags: .command)
            guard app.buttons["Editar"].firstMatch.waitForExistence(timeout: 5) else {
                throw TourFailure("a nota não voltou para a leitura")
            }
            settle(try appear("note-page-column", timeout: 5))
        }
        stop(10, "nota-ajustada", undo: .textScale) {
            let scale = app.buttons["Tamanho padrão do texto"].firstMatch
            guard scale.waitForExistence(timeout: 5) else { throw TourFailure("a pílula de zoom da nota não existe") }
            textScaleBefore = Self.percent(scale.value as? String)
            let fit = try appear("detail-fit-width", timeout: 5)
            if fit.isEnabled {
                fit.click()
                pending.insert(.textScale)
                test.addTeardownBlock { @MainActor in self.restoreTextScale() }
            }
            settle(try appear("note-page-column", timeout: 5))
        }
        stop(11, "pdf", reset: false) {
            try onBoard()
            try pasteFile(Self.readingPDF())
            let card = app.buttons["leitura-pdf"].firstMatch
            guard card.waitForExistence(timeout: 10) else { throw TourFailure("⌘V com o PDF não criou o cartão") }
            card.click()
            guard app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5) else { throw TourFailure("a página do PDF não abriu") }
            try appear("detail-zoom-pill", timeout: 5)
            // O botão de duas páginas espera a posição de leitura ser restaurada: habilitado, o PDF está montado.
            let twoPages = app.buttons["detail-two-pages"].firstMatch
            try wait("o PDF montado", timeout: 10) { twoPages.exists && twoPages.isEnabled }
            pause(0.8)  // desenho da primeira página: não há sinal observável
        }
        stop(12, "pdf-painel-sumario", reset: false) {
            try press("detail-panel-toggle")
            let panel = try appear("reading-panel", timeout: 5)
            try appear("reading-outline-row-2", timeout: 8)
            settle(panel)
        }
        stop(13, "pdf-busca", reset: false) {
            app.typeKey("f", modifierFlags: .command)
            let field = app.textFields["reading-search-field"].firstMatch
            guard field.waitForExistence(timeout: 5) else { throw TourFailure("⌘F não abriu a busca do painel") }
            // O foco pedido durante a animação é pedido de novo ~350 ms depois: digita só com o teclado já no campo.
            try wait("o campo de busca com o teclado", timeout: 5) { Self.keyboardFocused(field.debugDescription) }
            app.typeText("MURAL")
            let count = element("reading-search-count")
            try wait("o contador '1 de 2'", timeout: 10) { count.exists && count.label == "1 de 2" }
            settle(try appear("reading-panel", timeout: 5))
        }
        stop(14, "pdf-duas-paginas", undo: .twoPages) {
            // Painel fechado: as duas páginas ganham a largura toda.
            let panelToggle = app.buttons["detail-panel-toggle"].firstMatch
            if panelToggle.exists, panelToggle.label == "Ocultar painel de leitura" {
                panelToggle.click()
                _ = element("reading-panel").waitForNonExistence(timeout: 5)
            }
            let toggle = app.buttons["detail-two-pages"].firstMatch
            guard toggle.waitForExistence(timeout: 5) else { throw TourFailure("a pílula do PDF não tem o botão de duas páginas") }
            try wait("o botão de duas páginas habilitado", timeout: 8) { toggle.isEnabled }
            twoPagesWasOn = toggle.label == "Mostrar uma página"
            if !twoPagesWasOn {
                toggle.click()
                pending.insert(.twoPages)
                test.addTeardownBlock { @MainActor in self.restoreTwoPages() }
            }
            try wait("duas páginas ligadas") { toggle.label == "Mostrar uma página" }
            pause(0.8)  // o PDF refaz o desenho das páginas: não há sinal observável
        }
        stop(15, "foto") {
            try onBoard()
            try pasteFile(Self.photo())
            let card = app.buttons["tour-foto"].firstMatch
            guard card.waitForExistence(timeout: 10) else { throw TourFailure("⌘V com a imagem não criou o cartão") }
            card.click()
            let image = try appear("detail-image", timeout: 10)
            try appear("detail-zoom-pill", timeout: 5)
            settle(image)
        }
        stop(24, "ajustes-geral", settings: true) {
            try openSettings(tab: "Geral", marker: "settings-tutorial-button")
            settle(settingsWindow)
        }
        stop(25, "ajustes-tema-personalizado", settings: true, undo: .theme) {
            try openSettings(tab: "Geral", marker: "settings-theme-custom")
            let custom = app.buttons["settings-theme-custom"].firstMatch
            reveal(custom)
            custom.click()
            pending.insert(.theme)
            test.addTeardownBlock { @MainActor in self.restoreNeutralTheme() }
            let saturation = app.sliders["settings-theme-custom-saturation"].firstMatch
            guard saturation.waitForExistence(timeout: 5) else { throw TourFailure("Personalizado… não abriu o editor do tema") }
            reveal(saturation)
            settle(settingsWindow)
        }
        stop(26, "ajustes-painel", settings: true) {
            try openSettings(tab: "Painel", marker: "settings-menu-bar-icon")
            settle(settingsWindow)
        }
        stop(27, "tutorial", undo: .escape("tutorial-sheet")) {
            try onBoard()
            try press("toolbar-help")
            let sheet = try appear("tutorial-sheet", timeout: 5)
            // Com a folha entrando o foco cai no link de ocultar; a captura espera ele sair de lá.
            let hide = element("tutorial-hide-button")
            _ = try? wait("o foco fora do link", timeout: 3) { !Self.keyboardFocused(hide.debugDescription) }
            settle(sheet)
        }
        // As quatro páginas das boas-vindas: a folha fica aberta entre as paradas e só a última a fecha.
        for page in 1...4 {
            stop(27 + page, "boas-vindas-\(page)", reset: page == 4) {
                if page == 1 {
                    try onBoard()
                    try chooseMenuCommand("Boas-vindas ao Buvard")
                    try appear("welcome-sheet", timeout: 5)
                } else {
                    try press("welcome-next")
                }
                let demo = try appear("welcome-demo-\(page)", timeout: 5)
                let dots = element("welcome-page-dots")
                try wait("o indicador da página \(page)", timeout: 5) { dots.label == "Página \(page) de 4" }
                settle(demo)
            }
        }
        finish(part: "mural-de-exemplo")

        // Parte 2: 24 murais extras, para a lista rolar e a galeria ter o que mostrar (sem abas, a galeria ocupa a janela).
        launch(boards: 24)
        stop(3, "lista-rolada", reset: false) {
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-board-entry-'"))
            guard rows.firstMatch.waitForExistence(timeout: 15) else { throw TourFailure("a lista não mostra os murais de teste") }
            // Uma linha pelo nome: depois de rolar, a primeira da árvore já é outra.
            let row = rows.matching(NSPredicate(format: "label == %@", rows.firstMatch.label)).firstMatch
            let top = row.frame.minY
            // A rolagem é da lista que contém a linha, não da linha (um botão).
            app.scrollViews.containing(.button, identifier: row.identifier).firstMatch.scroll(byDeltaX: 0, deltaY: -500)
            try wait("a lista rolar", timeout: 5) { !row.exists || !row.isHittable || row.frame.minY < top - 100 }
            if row.exists { settle(row) }
        }
        stop(6, "galeria-grade", reset: false) {
            try appear("board-gallery", timeout: 15)
            let list = element("gallery-list")
            guard list.waitForExistence(timeout: 10) else { throw TourFailure("a galeria não tem os botões de formato") }
            galleryWasList = Self.isOn(list)
            if galleryWasList {
                element("gallery-grid").click()
                pending.insert(.galleryFormat)
                test.addTeardownBlock { @MainActor in self.restoreGalleryFormat() }
                try wait("a grade ligada") { !Self.isOn(list) }
            }
            try wait("murais na galeria", timeout: 10) { galleryCells.firstMatch.exists }
            settle(galleryCells.firstMatch)
        }
        stop(7, "galeria-lista", reset: false, undo: .galleryFormat) {
            let list = element("gallery-list")
            guard list.waitForExistence(timeout: 10) else { throw TourFailure("a galeria não tem os botões de formato") }
            list.click()
            pending.insert(.galleryFormat)
            test.addTeardownBlock { @MainActor in self.restoreGalleryFormat() }
            try wait("a lista ligada") { Self.isOn(list) }
            try wait("murais na galeria", timeout: 10) { galleryCells.firstMatch.exists }
            settle(galleryCells.firstMatch)
        }
        finish(part: "murais-extras")

        // Parte 3: larguras menores, cada uma com o app reaberto na largura (a lista de murais fica como o app a deixa).
        stop(33, "janela-1024", reset: false) {
            launch(width: 1024)
            try openExample()
        }
        stop(34, "janela-800", reset: false) {
            launch(width: 800)
            try openExample()
        }
        finish(part: "larguras")
    }

    // MARK: Paradas

    /// Executa a parada, anexa a captura e volta ao estado conhecido. O que falhar vira `XCTFail` (com `continueAfterFailure`), e o
    /// que o mural de teste não permite vira nota; nos dois casos o roteiro segue.
    /// - Parameters:
    ///   - settings: captura a janela de Ajustes, e não a do mural.
    ///   - reset: fecha folhas, Ajustes e páginas abertas depois da parada; desligado quando a próxima continua da mesma tela.
    ///   - undo: desfaz o que a parada mudou (preferência, modo da lista), depois da captura e mesmo se ela falhou.
    private func stop(
        _ number: Int, _ name: String, settings: Bool = false, reset: Bool = true, undo: Undo = .nothing,
        _ body: () throws -> Void
    ) {
        let label = String(format: "%02d %@", number, name)
        var failure: String?
        do {
            try body()
        } catch let skip as TourSkip {
            summary.append("PULADA \(label): \(skip.reason)")
            XCTContext.runActivity(named: "parada \(label) pulada: \(skip.reason)") { _ in }
            revert(undo)
            if reset { returnToBoard() }
            return
        } catch let problem as TourFailure {
            failure = problem.reason
        } catch {
            failure = "\(error)"
        }
        capture(number, name, settings: settings, failed: failure != nil)
        if let failure {
            summary.append("FALHOU \(label): \(failure)")
            XCTFail("parada \(label): \(failure)")
        } else {
            summary.append("ok \(label)")
        }
        revert(undo)
        if reset { returnToBoard() }
    }

    /// Uma folha de "adicionar por app": `field` prova que ela chegou; com `focuses`, a captura espera o teclado no campo.
    private func appSheetStop(_ number: Int, _ name: String, field: String, focuses: Bool = true, open: () throws -> Void) {
        stop(number, name, undo: .escape(field)) {
            try onBoard()
            try open()
            let target = try appear(field, timeout: 10)
            if focuses { _ = try? wait("o campo de busca com o teclado", timeout: 4) { Self.keyboardFocused(target.debugDescription) } }
            settle(target)
        }
    }

    private func revert(_ action: Undo) {
        switch action {
        case .nothing: break
        case .sidebarMode: _ = try? chooseSidebarMode("Murais")
        case .searchField: clearSidebarSearch()
        case .textScale: restoreTextScale()
        case .twoPages: restoreTwoPages()
        case .theme: restoreNeutralTheme()
        case .galleryFormat: restoreGalleryFormat()
        case .escape(let identifier): escape(closing: identifier)
        }
    }

    private func capture(_ number: Int, _ name: String, settings: Bool, failed: Bool) {
        if !settings { park() }
        var target = settings ? settingsWindow : app.windows.firstMatch
        if !target.exists { target = app.windows.firstMatch }
        guard target.exists else { return }
        let shot = XCTAttachment(screenshot: target.screenshot())
        shot.name = "tour-\(tag)-\(String(format: "%02d", number))-\(name)" + (failed ? "-FALHOU" : "")
        shot.lifetime = .keepAlways
        test.add(shot)
    }

    /// Encerra a parte atual e anexa o resumo do que passou, falhou ou foi pulado.
    private func finish(part: String) {
        let note = XCTAttachment(string: summary.joined(separator: "\n"))
        note.name = "tour-\(tag)-resumo-\(part)"
        note.lifetime = .keepAlways
        test.add(note)
        summary = []
    }

    // MARK: Estado conhecido

    private func launch(boards: Int = 0, width: Int? = nil) {
        app.terminate()
        // Os pares de preferência vêm antes de "-uiTesting": depois dele, o macOS os leria como valor daquele argumento.
        // `-showsTutorialButton YES`: a parada do tutorial precisa do botão de ajuda à vista, qualquer que seja a preferência gravada.
        var arguments = ["-ApplePersistenceIgnoreState", "YES", "-showsTutorialButton", "YES"]
        // Sempre forçada: sem o par, a rodada "clara" seguiria o macOS e sairia escura num Mac em modo escuro.
        arguments += ["-appAppearance", dark ? "dark" : "light"]
        if boards > 0 { arguments += ["-uiTestingBoards", "\(boards)"] }
        if let width { arguments += ["-uiTestingWindowWidth", "\(width)"] }
        app.launchArguments = arguments + ["-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize(width: width.map { CGFloat($0) })
    }

    /// Sem abas a janela abre com a lista de murais à mostra: abre o rascunho de exemplo, que deixa a lista aberta.
    private func openExample() throws {
        try appear("welcome-draft-entry", timeout: 15).click()
        let cottage = app.buttons["The Cottage"].firstMatch
        guard cottage.waitForExistence(timeout: 15) else { throw TourFailure("o mural de exemplo não abriu") }
        settle(cottage)
    }

    /// O mural de exemplo à frente, com a lista de murais fechada (a tela cheia que os cartões e as páginas usam).
    private func onBoard() throws {
        try setSidebar(open: false)
        guard app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 5) else {
            throw TourFailure("o mural de exemplo não está à vista")
        }
    }

    /// A lista de murais abre e fecha pelo botão ao lado dos semáforos; `sidebar-search` só existe com ela aberta (modo Murais).
    private func setSidebar(open: Bool) throws {
        guard element("sidebar-search").exists != open else { return }
        try press("murals-sidebar-button")
        try wait("a lista de murais \(open ? "aberta" : "fechada")", timeout: 5) { element("sidebar-search").exists == open }
    }

    private func chooseSidebarMode(_ name: String) throws {
        let label = NSPredicate(format: "label == %@", name)
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        guard segment.waitForExistence(timeout: 5) else { throw TourFailure("o seletor da lista não tem o segmento \(name)") }
        segment.click()
    }

    private func clearSidebarSearch() {
        let clear = element("sidebar-search-clear")
        guard clear.exists else { return }
        clear.click()
        _ = element("search-summary").waitForNonExistence(timeout: 5)
    }

    /// Volta ao mural de exemplo: fecha Ajustes, folhas e popovers, desmarca cartões e sai de pastas e páginas. Cada passo espera o
    /// que fechou sumir, e o laço tem teto para um passo que não resolve não prender o roteiro.
    private func returnToBoard() {
        dismiss(while: { settingsWindow.exists }, closeSettings)
        dismiss(
            while: {
                app.sheets.firstMatch.exists || app.popovers.firstMatch.exists || element("welcome-sheet").exists
                    || element("tutorial-sheet").exists
            },
            { app.typeKey(.escape, modifierFlags: []) })
        dismiss(while: { element("selection-bar").exists }, { element("selection-bar").buttons["Cancelar"].firstMatch.click() })
        dismiss(while: { app.buttons["Voltar"].firstMatch.exists }, { app.buttons["Voltar"].firstMatch.click() })
    }

    private func dismiss(while isOpen: () -> Bool, _ close: () -> Void) {
        for _ in 0..<4 where isOpen() {
            close()
            let deadline = Date().addingTimeInterval(2)
            while isOpen(), Date() < deadline { pause(0.1) }
        }
    }

    private func closeSettings() {
        let window = settingsWindow
        guard window.exists else { return }
        let close = window.buttons[XCUIIdentifierCloseWindow]
        if close.exists { close.click() } else { app.typeKey("w", modifierFlags: .command) }
        _ = window.waitForNonExistence(timeout: 3)
    }

    private func escape(closing identifier: String) {
        let target = element(identifier)
        for _ in 0..<2 where target.exists {
            app.typeKey(.escape, modifierFlags: [])
            _ = target.waitForNonExistence(timeout: 3)
        }
    }

    /// O ponteiro fora de tudo que reage a ele (dica de botão, realce de linha): embaixo, no vazio do mural, ou na margem da página.
    private func park() {
        guard app.state != .notRunning else { return }
        let window = app.windows.firstMatch
        guard window.exists else { return }
        let isPage = element("detail-zoom-pill").exists
        window.coordinate(withNormalizedOffset: CGVector(dx: isPage ? 0.02 : 0.5, dy: isPage ? 0.6 : 0.97)).hover()
        pause(0.3)  // o realce de passar o ponteiro some em animação: não há sinal observável
    }

    // MARK: Ajustes

    /// A janela de Ajustes: a única com identificadores `settings-*` (a lista de murais tem `sidebar-settings`, que não casa).
    private var settingsWindow: XCUIElement {
        app.windows.containing(NSPredicate(format: "identifier BEGINSWITH 'settings-'")).firstMatch
    }

    private func openSettings(tab: String, marker: String) throws {
        app.typeKey(",", modifierFlags: .command)
        let tabButton = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", tab, tab))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        guard tabButton.waitForExistence(timeout: 10) else { throw TourFailure("a aba \(tab) dos Ajustes não existe") }
        tabButton.click()
        try appear(marker, timeout: 5)
    }

    /// Rola o formulário dos Ajustes até o controle ficar à vista (a aba Geral é mais alta que a janela).
    /// Leva o controle dos Ajustes à vista andando com o Tab: o formulário rola até o controle com o foco. A rolagem sintética do
    /// teste não move o formulário dos Ajustes (o mesmo caminho de `CustomThemeLiveUITests`).
    private func reveal(_ target: XCUIElement) {
        for _ in 0..<80 where !target.isHittable { app.typeKey(.tab, modifierFlags: []) }
    }

    // MARK: Preferências devolvidas

    private func restoreNeutralTheme() {
        guard pending.contains(.theme), app.state != .notRunning else { return }
        let openedHere = !settingsWindow.exists
        if openedHere { _ = try? openSettings(tab: "Geral", marker: "settings-theme-neutral") }
        let neutral = app.buttons["settings-theme-neutral"].firstMatch
        if neutral.waitForExistence(timeout: 5) {
            reveal(neutral)
            if !neutral.isSelected {
                neutral.click()
                _ = try? wait("o tema Neutro marcado", timeout: 5) { neutral.isSelected }
            }
            if neutral.isSelected { pending.remove(.theme) }
        }
        if openedHere { closeSettings() }
    }

    private func restoreTwoPages() {
        guard pending.contains(.twoPages), app.state != .notRunning else { return }
        let toggle = app.buttons["detail-two-pages"].firstMatch
        guard toggle.exists, toggle.isEnabled else { return }
        if (toggle.label == "Mostrar uma página") != twoPagesWasOn {
            toggle.click()
            _ = try? wait("as duas páginas como antes", timeout: 5) { (toggle.label == "Mostrar uma página") == twoPagesWasOn }
        }
        if (toggle.label == "Mostrar uma página") == twoPagesWasOn { pending.remove(.twoPages) }
    }

    /// A escala do texto vai e volta pelos botões da pílula (passos de 10 %), até o valor que tinha antes do "Ajustar à largura".
    private func restoreTextScale() {
        guard pending.contains(.textScale), app.state != .notRunning else { return }
        let scale = app.buttons["Tamanho padrão do texto"].firstMatch
        guard scale.exists else { return }
        let target = textScaleBefore ?? 100
        for _ in 0..<15 {
            guard let now = Self.percent(scale.value as? String) else { return }
            if now == target {
                pending.remove(.textScale)
                return
            }
            app.buttons[now > target ? "Diminuir o texto" : "Aumentar o texto"].firstMatch.click()
            _ = try? wait("a escala do texto mudar", timeout: 2) { Self.percent(scale.value as? String) != now }
        }
    }

    /// O formato da galeria (grade ou lista) é guardado entre execuções. Com um mural na frente, a casa leva à galeria e ⌘W volta.
    private func restoreGalleryFormat() {
        guard pending.contains(.galleryFormat), app.state != .notRunning else { return }
        let home = app.buttons["toolbar-home"].firstMatch
        let cameFromBoard = home.exists && home.isHittable
        if cameFromBoard { home.click() }
        let list = element("gallery-list")
        guard list.waitForExistence(timeout: 5) else { return }
        if Self.isOn(list) != galleryWasList {
            element(galleryWasList ? "gallery-list" : "gallery-grid").click()
            _ = try? wait("o formato da galeria como antes", timeout: 5) { Self.isOn(list) == galleryWasList }
        }
        if Self.isOn(list) == galleryWasList { pending.remove(.galleryFormat) }
        if cameFromBoard { app.typeKey("w", modifierFlags: .command) }
    }

    // MARK: Esperas e comandos

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private var galleryCells: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gallery-board-'"))
    }

    @discardableResult
    private func appear(_ identifier: String, timeout: TimeInterval = 10) throws -> XCUIElement {
        let found = element(identifier)
        guard found.waitForExistence(timeout: timeout) else { throw TourFailure("não apareceu: \(identifier)") }
        return found
    }

    private func press(_ identifier: String, timeout: TimeInterval = 10) throws {
        let button = app.buttons[identifier].firstMatch
        guard button.waitForExistence(timeout: timeout) else { throw TourFailure("botão ausente: \(identifier)") }
        button.click()
    }

    /// Espera a condição por predicado (sem `Thread.sleep`): consulta a cada 0,1 s até o prazo.
    private func wait(_ what: String, timeout: TimeInterval = 8, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { throw TourFailure("tempo esgotado esperando \(what)") }
            pause(0.1)
        }
    }

    /// Espera o quadro do elemento parar de mudar (três leituras iguais seguidas, até 3 s): a entrada de folhas e páginas anima.
    private func settle(_ target: XCUIElement) {
        guard target.exists else { return }
        var last = target.frame
        var steady = 0
        let deadline = Date().addingTimeInterval(3)
        while steady < 3, Date() < deadline {
            pause(0.15)
            let current = target.frame
            steady = current == last ? steady + 1 : 0
            last = current
        }
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Escolhe um comando da barra de menus, achando o menu pelo comando (vale em qualquer idioma). A barra fica oculta até o ponteiro
    /// chegar ao topo da tela.
    private func chooseMenuCommand(_ title: String) throws {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        guard menuBar.waitForExistence(timeout: 5) else { throw TourFailure("o app não tem barra de menus") }
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: title).firstMatch
        guard menu.waitForExistence(timeout: 5) else { throw TourFailure("o comando \(title) não está em nenhum menu") }
        try wait("o menu no topo da tela", timeout: 5) { menu.isHittable }
        menu.click()
        app.menuItems[title].firstMatch.click()
    }

    /// Abre "Apps…" na barra e escolhe a linha do app no popover; app que não está neste Mac deixa a linha desabilitada.
    private func openAppSource(_ rawValue: String) throws {
        try press("create-apps-button")
        let row = app.popovers.descendants(matching: .any)["create-app-\(rawValue)"].firstMatch
        guard row.waitForExistence(timeout: 5) else { throw TourFailure("o popover não lista \(rawValue)") }
        guard row.isEnabled else { throw TourSkip("\(rawValue) não está instalado neste Mac") }
        row.click()
    }

    /// ⌘V com o arquivo na área de transferência cria o cartão no mural.
    private func pasteFile(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
    }

    // MARK: Leitura de estados

    /// O foco do teclado não é propriedade pública do elemento no macOS: só aparece na linha "Attributes:" da descrição de depuração.
    private static func keyboardFocused(_ debugDescription: String) -> Bool {
        debugDescription.split(separator: "\n").first { $0.hasPrefix("Attributes:") }?.contains("Keyboard Focused") ?? false
    }

    /// Botão de formato da galeria ligado: o valor sai como número ou como texto, conforme a versão do sistema.
    private static func isOn(_ button: XCUIElement) -> Bool {
        (button.value as? Int) == 1 || (button.value as? String) == "1"
    }

    /// "110%" → 110.
    private static func percent(_ text: String?) -> Int? {
        text.flatMap { Int($0.filter(\.isNumber)) }
    }

    // MARK: Arquivos de teste

    private static func temporaryFile(_ name: String, _ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    /// Imagem em degradê gerada no teste (nenhuma imagem é versionada): azul-esverdeado à esquerda, violeta à direita.
    private static func photo() throws -> URL {
        let width = 1200
        let height = 800
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32),
            let pixels = rep.bitmapData
        else { throw TourFailure("não foi possível montar a imagem de teste") }
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                pixels[offset] = UInt8(40 + 180 * x / width)
                pixels[offset + 1] = UInt8(90 + 100 * y / height)
                pixels[offset + 2] = UInt8(220 - 120 * x / width)
                pixels[offset + 3] = 255
            }
        }
        guard let png = rep.representation(using: .png, properties: [:]) else { throw TourFailure("a imagem de teste não virou PNG") }
        return try temporaryFile("tour-foto.png", png)
    }

    /// PDF de três páginas com texto de verdade e sumário de três itens; "mural" aparece duas vezes (páginas 1 e 2).
    private static func readingPDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("leitura-pdf.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw TourFailure("não foi possível criar o PDF de teste") }
        let pages = [
            // "mural" tem de aparecer aqui também: a parada 13 busca "MURAL" e espera "1 de 2" (com o nome do app no lugar da
            // palavra, a busca achava só a da página 2).
            "Primeira página sobre o Buvard: um mural para guardar ideias.",
            "Segunda página com outra menção ao mural, em minúsculas.",
            "Terceira página, sem nenhuma das palavras buscadas.",
        ]
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(
                in: CGRect(x: 72, y: 72, width: 468, height: 648), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        let titles = ["Primeira", "Segunda", "Terceira"]
        let children: [[CFString: Any]] = titles.enumerated().map { index, title in
            [kCGPDFOutlineTitle: title, kCGPDFOutlineDestination: index + 1]
        }
        CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: children] as CFDictionary)
        context.closePDF()
        return url
    }
}
