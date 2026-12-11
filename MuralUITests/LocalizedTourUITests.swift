import AppKit
import XCTest

/// Roteiro multi-idioma e de pseudo-idioma (L6): confere cortes, sobreposições e telas principais nos 5 idiomas
/// (`pt-BR`, `en`, `es`, `de`, `fr`) e com texto dobrado (`-NSDoubleLocalizedStrings YES`), no claro e no escuro.
///
/// Só roda com `TEST_RUNNER_MURAL_L6=1` (sem a variável cada teste se pula, e a suíte normal não fica mais lenta):
/// `TEST_RUNNER_MURAL_L6=1 scripts/ui-tests.sh MuralUITests/LocalizedTourUITests/testPseudoLanguage`
/// Se `TEST_RUNNER_MURAL_L6_OUT` apontar para uma pasta, além de anexar cada PNG ao `.xcresult`, salva as capturas direto lá.
final class LocalizedTourUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testPseudoLanguage() throws {
        try requireEnabled()
        LocalizedTour(test: self, spec: .pseudo, dark: false, fullStress: true).run()
        LocalizedTour(test: self, spec: .pseudo, dark: true, fullStress: false).run()
    }

    @MainActor
    func testLocalePtBR() throws {
        try requireEnabled()
        runLocale(.ptBR)
    }

    @MainActor
    func testLocaleEn() throws {
        try requireEnabled()
        runLocale(.en)
    }

    @MainActor
    func testLocaleEs() throws {
        try requireEnabled()
        runLocale(.es)
    }

    @MainActor
    func testLocaleDe() throws {
        try requireEnabled()
        runLocale(.de)
    }

    @MainActor
    func testLocaleFr() throws {
        try requireEnabled()
        runLocale(.fr)
    }

    @MainActor
    private func requireEnabled() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_L6"] == "1",
            "roteiro L6 multi-idioma: rode com TEST_RUNNER_MURAL_L6=1"
        )
    }

    @MainActor
    private func runLocale(_ spec: LocaleSpec) {
        LocalizedTour(test: self, spec: spec, dark: false, fullStress: false).run()
        LocalizedTour(test: self, spec: spec, dark: true, fullStress: false).run()
    }
}

private struct LocaleSpec {
    let code: String
    let language: String
    let locale: String
    let doubleStrings: Bool
    let muralsMode: String
    let drawMode: String
    let diagramsMode: String
    let generalTab: String
    let panelTab: String
    let welcomeMenu: String

    static let pseudo = LocaleSpec(
        code: "pseudo", language: "pt-BR", locale: "pt_BR", doubleStrings: true,
        muralsMode: "Murais", drawMode: "Desenhar", diagramsMode: "Diagramas",
        generalTab: "Geral", panelTab: "Painel", welcomeMenu: "Boas-vindas ao Buvard"
    )
    static let ptBR = LocaleSpec(
        code: "pt-BR", language: "pt-BR", locale: "pt_BR", doubleStrings: false,
        muralsMode: "Murais", drawMode: "Desenhar", diagramsMode: "Diagramas",
        generalTab: "Geral", panelTab: "Painel", welcomeMenu: "Boas-vindas ao Buvard"
    )
    static let en = LocaleSpec(
        code: "en", language: "en", locale: "en_US", doubleStrings: false,
        muralsMode: "Boards", drawMode: "Draw", diagramsMode: "Diagrams",
        generalTab: "General", panelTab: "Panel", welcomeMenu: "Welcome to Buvard"
    )
    static let es = LocaleSpec(
        code: "es", language: "es", locale: "es_ES", doubleStrings: false,
        muralsMode: "Tableros", drawMode: "Dibujar", diagramsMode: "Diagramas",
        generalTab: "General", panelTab: "Panel", welcomeMenu: "Te damos la bienvenida a Buvard"
    )
    static let de = LocaleSpec(
        code: "de", language: "de", locale: "de_DE", doubleStrings: false,
        muralsMode: "Boards", drawMode: "Zeichnen", diagramsMode: "Diagramme",
        generalTab: "Allgemein", panelTab: "Panel", welcomeMenu: "Willkommen bei Buvard"
    )
    static let fr = LocaleSpec(
        code: "fr", language: "fr", locale: "fr_FR", doubleStrings: false,
        muralsMode: "Tableaux", drawMode: "Dessiner", diagramsMode: "Diagrammes",
        generalTab: "Général", panelTab: "Panneau", welcomeMenu: "Bienvenue dans Buvard"
    )
}

private struct LocalizedTourSkip: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

private struct LocalizedTourFailure: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

private enum LocalizedUndo {
    case nothing, muralsSidebarMode
    case escape(String)
}

@MainActor
private final class LocalizedTour {
    let test: XCTestCase
    let spec: LocaleSpec
    let dark: Bool
    /// `true` no pseudo-idioma claro: cobre folhas de apps, todas as 5 páginas de boas-vindas, galeria em lista e janela 800 pt.
    let fullStress: Bool
    let app = XCUIApplication()
    private var summary: [String] = []

    private var appearanceTag: String { dark ? "escuro" : "claro" }
    private var runTag: String { "l6-\(spec.code)-\(appearanceTag)" }

    init(test: XCTestCase, spec: LocaleSpec, dark: Bool, fullStress: Bool) {
        self.test = test
        self.spec = spec
        self.dark = dark
        self.fullStress = fullStress
    }

    func run() {
        test.addTeardownBlock { @MainActor in self.app.terminate() }

        // Parte 1: mural localizado de boas-vindas, barra lateral, cartões, leitura, folhas e Ajustes.
        launch()
        stop(1, "mural-lista-aberta", reset: false) {
            try openLocalizedSample()
            try wait("a lista de murais aberta") { element("sidebar-search").exists }
        }
        stop(2, "mural-cheio", reset: false) {
            try setSidebar(open: false)
            if let first = try boardCards().first { settle(first) }
        }
        stop(3, "pasta-aberta") {
            try onBoard()
            let cards = try boardCards()
            guard cards.count >= 3 else { throw LocalizedTourFailure("faltou a pasta do mural localizado (\(cards.count) cartões)") }
            let folder = cards[2]
            folder.hover()
            pause(0.3)
            folder.click()
            let back = try appear("floating-back-button", timeout: 5)
            settle(back)
        }
        stop(4, "nota-leitura") {
            try onBoard()
            let cards = try boardCards()
            guard let note = cards.first else { throw LocalizedTourFailure("faltou a nota do mural localizado") }
            note.click()
            let column = try appear("note-page-column", timeout: 8)
            try appear("detail-zoom-pill", timeout: 5)
            settle(column)
        }
        stop(5, "barra-desenhar", reset: false, undo: .muralsSidebarMode) {
            try setSidebar(open: true)
            try chooseSidebarMode(index: 1, title: spec.drawMode)
            settle(try appear("ink-panel", timeout: 5))
        }
        stop(6, "barra-diagramas", reset: false, undo: .muralsSidebarMode) {
            try setSidebar(open: true)
            try chooseSidebarMode(index: 2, title: spec.diagramsMode)
            settle(try appear("diagram-editor-preview", timeout: 5))
        }
        stop(7, "apps-popover", undo: .escape("create-app-maps")) {
            try onBoard()
            try press("create-apps-button")
            settle(try appear("create-app-maps", timeout: 5))
        }
        if fullStress {
            stop(8, "selecao") {
                try onBoard()
                let cards = try boardCards()
                guard cards.count >= 2 else { throw LocalizedTourFailure("faltam cartões para seleção") }
                XCUIElement.perform(withKeyModifiers: .command) {
                    cards[0].click()
                    cards[1].click()
                }
                settle(try appear("selection-bar", timeout: 5))
            }
            appSheetStop(9, "folha-lugares", field: "place-search-field") { try openAppSource("maps") }
            appSheetStop(10, "folha-atalhos", field: "shortcut-picker-search") { try openAppSource("shortcuts") }
            appSheetStop(11, "folha-gravador", field: "voice-memo-choose") { try openAppSource("voiceMemos") }
            appSheetStop(12, "folha-calendario", field: "calendar-picker-search") { try press("create-calendar-button") }
            appSheetStop(13, "folha-lembretes", field: "reminder-picker-search") { try press("create-reminders-button") }
            stop(14, "tema-popover", undo: .escape("theme-warm")) {
                try onBoard()
                try press("toolbar-theme")
                settle(try appear("theme-warm", timeout: 5))
            }
            stop(15, "tutorial", undo: .escape("tutorial-sheet")) {
                try onBoard()
                try press("toolbar-help")
                settle(try appear("tutorial-sheet", timeout: 5))
            }
        }

        let welcomePages = fullStress ? 1...5 : 1...1
        for page in welcomePages {
            stop(15 + page, "boas-vindas-\(page)", reset: page == welcomePages.upperBound) {
                if page == 1 {
                    try onBoard()
                    try openWelcomeSheet()
                    try appear("welcome-sheet", timeout: 5)
                } else {
                    try press("welcome-next")
                }
                settle(try appear("welcome-demo-\(page)", timeout: 5))
            }
        }

        stop(21, "ajustes-geral", settings: true, reset: false) {
            try openSettings(tabIndex: 0, tabTitle: spec.generalTab, marker: "settings-tutorial-button")
            settle(settingsWindow)
        }
        stop(22, "ajustes-painel", settings: true) {
            try openSettings(tabIndex: 1, tabTitle: spec.panelTab, marker: "settings-menu-bar-icon")
            settle(settingsWindow)
        }
        stop(23, "pdf-leitura") {
            try onBoard()
            try pasteFile(Self.readingPDF())
            let pdfCard = app.scrollViews["board-canvas"].firstMatch.buttons
                .matching(NSPredicate(format: "label CONTAINS 'Buvard-PDF'")).firstMatch
            guard pdfCard.waitForExistence(timeout: 10) else { throw LocalizedTourFailure("⌘V com o PDF não criou o cartão") }
            pdfCard.click()
            try appear("detail-zoom-pill", timeout: 8)
            let twoPages = app.buttons["detail-two-pages"].firstMatch
            try wait("o PDF montado", timeout: 10) { twoPages.exists && twoPages.isEnabled }
            try press("detail-panel-toggle")
            let panel = try appear("reading-panel", timeout: 5)
            try appear("reading-outline-row-2", timeout: 8)
            settle(panel)
            pause(0.5)
        }
        finish(part: "principal")

        // Parte 2: galeria com 6 murais (grade e, no estresse de pseudo-idioma, lista).
        launch(boards: 6)
        stop(24, "galeria-grade", reset: false) {
            try appear("board-gallery", timeout: 15)
            let list = element("gallery-list")
            guard list.waitForExistence(timeout: 10) else { throw LocalizedTourFailure("botões de formato da galeria ausentes") }
            if Self.isOn(list) {
                element("gallery-grid").click()
                try wait("a grade ligada") { !Self.isOn(list) }
            }
            try wait("murais na galeria", timeout: 10) { galleryCells.firstMatch.exists }
            settle(galleryCells.firstMatch)
        }
        if fullStress {
            stop(25, "galeria-lista", reset: false) {
                let list = element("gallery-list")
                guard list.waitForExistence(timeout: 10) else { throw LocalizedTourFailure("botão de lista da galeria ausente") }
                list.click()
                try wait("a lista ligada") { Self.isOn(list) }
                try wait("murais na galeria", timeout: 10) { galleryCells.firstMatch.exists }
                settle(galleryCells.firstMatch)
            }
        }
        finish(part: "galeria")

        // Parte 3 (pseudo-idioma): largura mínima 800 pt para pegar qualquer corte em barra estreita.
        if fullStress {
            stop(26, "janela-800", reset: false) {
                launch(width: 800)
                try openLocalizedSample()
            }
            finish(part: "largura")
        }
    }

    // MARK: Paradas e capturas

    private func stop(
        _ number: Int, _ name: String, settings: Bool = false, reset: Bool = true, undo: LocalizedUndo = .nothing,
        _ body: () throws -> Void
    ) {
        let label = String(format: "%02d %@", number, name)
        var failure: String?
        do {
            try body()
        } catch let skip as LocalizedTourSkip {
            summary.append("PULADA \(label): \(skip.reason)")
            revert(undo)
            if reset { returnToBoard() }
            return
        } catch let problem as LocalizedTourFailure {
            failure = problem.reason
        } catch {
            failure = "\(error)"
        }
        capture(number, name, settings: settings, failed: failure != nil)
        if let failure {
            summary.append("FALHOU \(label): \(failure)")
            XCTFail("\(runTag) parada \(label): \(failure)")
        } else {
            summary.append("ok \(label)")
        }
        revert(undo)
        if reset { returnToBoard() }
    }

    private func appSheetStop(_ number: Int, _ name: String, field: String, open: () throws -> Void) {
        stop(number, name, undo: .escape(field)) {
            try onBoard()
            try open()
            settle(try appear(field, timeout: 10))
        }
    }

    private func revert(_ action: LocalizedUndo) {
        switch action {
        case .nothing: break
        case .muralsSidebarMode: _ = try? chooseSidebarMode(index: 0, title: spec.muralsMode)
        case .escape(let identifier): escape(closing: identifier)
        }
    }

    private func capture(_ number: Int, _ name: String, settings: Bool, failed: Bool) {
        if !settings { park() }
        var target = settings ? settingsWindow : app.windows.firstMatch
        if !target.exists { target = app.windows.firstMatch }
        guard target.exists else { return }
        let screenshot = target.screenshot()
        let fileStem = String(format: "%02d-%@", number, name) + (failed ? "-FALHOU" : "")
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(runTag)-\(fileStem)"
        attachment.lifetime = .keepAlways
        test.add(attachment)

        if let outDir = ProcessInfo.processInfo.environment["MURAL_L6_OUT"], !outDir.isEmpty {
            let folder = URL(fileURLWithPath: outDir, isDirectory: true)
                .appendingPathComponent("\(spec.code)-\(appearanceTag)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent("\(fileStem).png")
            try? screenshot.pngRepresentation.write(to: fileURL)
        }
    }

    private func finish(part: String) {
        let note = XCTAttachment(string: summary.joined(separator: "\n"))
        note.name = "\(runTag)-resumo-\(part)"
        note.lifetime = .keepAlways
        test.add(note)
        summary = []
    }

    // MARK: Estado conhecido e navegação independente de idioma

    private func launch(boards: Int = 0, width: Int? = nil) {
        app.terminate()
        var arguments = [
            "-ApplePersistenceIgnoreState", "YES",
            "-showsTutorialButton", "YES",
            "-appAppearance", dark ? "dark" : "light",
        ]
        if spec.doubleStrings { arguments += ["-NSDoubleLocalizedStrings", "YES"] }
        if boards > 0 { arguments += ["-uiTestingBoards", "\(boards)"] }
        if let width { arguments += ["-uiTestingWindowWidth", "\(width)"] }
        // Flags sem valor sempre por último para não confundir o `NSArgumentDomain`.
        arguments += ["-uiTesting", "-uiTestingLocalizedSample"]
        app.launchArguments = arguments
        app.launch(language: spec.language, locale: spec.locale)
        app.activate()
        app.assertDefaultWindowSize(width: width.map { CGFloat($0) })
    }

    private func openLocalizedSample() throws {
        try appear("welcome-draft-entry", timeout: 15).click()
        let canvas = app.scrollViews["board-canvas"].firstMatch
        guard canvas.waitForExistence(timeout: 15) else { throw LocalizedTourFailure("o mural localizado não abriu") }
        try wait("os cartões do mural localizado", timeout: 15) {
            self.largeCanvasButtons().count >= 3
        }
        settle(canvas)
    }

    private func onBoard() throws {
        try setSidebar(open: false)
        let canvas = app.scrollViews["board-canvas"].firstMatch
        guard canvas.waitForExistence(timeout: 5) else { throw LocalizedTourFailure("o mural não está à vista") }
    }

    private func boardCards() throws -> [XCUIElement] {
        let cards = largeCanvasButtons()
        guard !cards.isEmpty else { throw LocalizedTourFailure("nenhum cartão grande encontrado no mural") }
        return cards
    }

    /// Cartões de topo do mural localizado ordenados da esquerda para a direita: 0 = nota, 1 = lista, 2 = pasta.
    private func largeCanvasButtons() -> [XCUIElement] {
        let canvas = app.scrollViews["board-canvas"].firstMatch
        guard canvas.exists else { return [] }
        return canvas.buttons.allElementsBoundByIndex
            .filter { $0.exists && $0.frame.width >= 120 && $0.frame.height >= 120 }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    private func setSidebar(open: Bool) throws {
        let picker = element("sidebar-mode")
        guard picker.exists != open else { return }
        try press("murals-sidebar-button")
        try wait("a barra lateral \(open ? "aberta" : "fechada")", timeout: 5) { picker.exists == open }
    }

    private func chooseSidebarMode(index: Int, title: String) throws {
        let containsTitle = NSPredicate(format: "label CONTAINS %@", title)
        let picker = element("sidebar-mode")
        guard picker.waitForExistence(timeout: 5) else { throw LocalizedTourFailure("o seletor da barra lateral não existe") }
        let radio = picker.radioButtons.matching(containsTitle).firstMatch
        if radio.exists {
            radio.click()
            return
        }
        let button = picker.buttons.matching(containsTitle).firstMatch
        if button.exists {
            button.click()
            return
        }
        let indexedRadio = picker.radioButtons.element(boundBy: index)
        if indexedRadio.exists {
            indexedRadio.click()
            return
        }
        let indexedButton = picker.buttons.element(boundBy: index)
        guard indexedButton.exists else { throw LocalizedTourFailure("segmento \(index) (\(title)) não encontrado") }
        indexedButton.click()
    }

    private func openWelcomeSheet() throws {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        guard menuBar.waitForExistence(timeout: 5) else { throw LocalizedTourFailure("barra de menus ausente") }
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()

        var helpMenu = app.menuBars.menuBarItems.containing(.menuItem, identifier: "help-welcome").firstMatch
        if !helpMenu.waitForExistence(timeout: 2) {
            let count = app.menuBars.menuBarItems.count
            guard count > 0 else { throw LocalizedTourFailure("nenhum menu na barra") }
            helpMenu = app.menuBars.menuBarItems.element(boundBy: count - 1)
        }
        try wait("o menu Ajuda no topo da tela", timeout: 5) { helpMenu.isHittable }
        helpMenu.click()

        let item = app.menuItems.matching(
            NSPredicate(format: "identifier == 'help-welcome' OR title CONTAINS %@", spec.welcomeMenu)
        ).firstMatch
        guard item.waitForExistence(timeout: 5) else {
            app.typeKey(.escape, modifierFlags: [])
            throw LocalizedTourFailure("item de boas-vindas ausente no menu Ajuda")
        }
        item.click()
    }

    private func openAppSource(_ rawValue: String) throws {
        try press("create-apps-button")
        let row = app.popovers.descendants(matching: .any)["create-app-\(rawValue)"].firstMatch
        guard row.waitForExistence(timeout: 5) else { throw LocalizedTourFailure("popover de apps não lista \(rawValue)") }
        guard row.isEnabled else { throw LocalizedTourSkip("\(rawValue) não está instalado neste Mac") }
        row.click()
    }

    private var settingsWindow: XCUIElement {
        app.windows.containing(NSPredicate(format: "identifier BEGINSWITH 'settings-'")).firstMatch
    }

    private func openSettings(tabIndex: Int, tabTitle: String, marker: String) throws {
        if !settingsWindow.exists {
            app.typeKey(",", modifierFlags: .command)
            guard settingsWindow.waitForExistence(timeout: 10) else { throw LocalizedTourFailure("a janela de Ajustes não abriu") }
        }
        let predicate = NSPredicate(
            format: "(label CONTAINS %@ OR title CONTAINS %@) AND elementType != %d",
            tabTitle, tabTitle, XCUIElement.ElementType.staticText.rawValue
        )
        var tabButton = settingsWindow.descendants(matching: .any).matching(predicate).firstMatch
        if !tabButton.waitForExistence(timeout: 2) {
            tabButton = settingsWindow.toolbars.firstMatch.buttons.element(boundBy: tabIndex)
        }
        guard tabButton.waitForExistence(timeout: 5) else { throw LocalizedTourFailure("a aba \(tabTitle) dos Ajustes não existe") }
        tabButton.click()
        try appear(marker, timeout: 5)
    }

    private func returnToBoard() {
        dismiss(while: { settingsWindow.exists }, closeSettings)
        dismiss(
            while: {
                app.sheets.firstMatch.exists || app.popovers.firstMatch.exists || element("welcome-sheet").exists
                    || element("tutorial-sheet").exists
            },
            { app.typeKey(.escape, modifierFlags: []) })
        dismiss(
            while: { element("selection-bar").exists },
            {
                let cancel = app.buttons["selection-cancel"].firstMatch
                if cancel.exists { cancel.click() } else { app.typeKey(.escape, modifierFlags: []) }
            })
        dismiss(
            while: { app.buttons["floating-back-button"].firstMatch.exists || element("detail-zoom-pill").exists },
            {
                let back = app.buttons["floating-back-button"].firstMatch
                if back.exists { back.click() } else { app.typeKey("[", modifierFlags: .command) }
            })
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

    private func park() {
        guard app.state != .notRunning else { return }
        let window = app.windows.firstMatch
        guard window.exists else { return }
        let isPage = element("detail-zoom-pill").exists
        window.coordinate(withNormalizedOffset: CGVector(dx: isPage ? 0.02 : 0.5, dy: isPage ? 0.6 : 0.97)).hover()
        pause(0.3)
    }

    // MARK: Esperas e arquivos de teste

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private var galleryCells: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gallery-board-'"))
    }

    @discardableResult
    private func appear(_ identifier: String, timeout: TimeInterval = 10) throws -> XCUIElement {
        let found = element(identifier)
        guard found.waitForExistence(timeout: timeout) else { throw LocalizedTourFailure("não apareceu: \(identifier)") }
        return found
    }

    private func press(_ identifier: String, timeout: TimeInterval = 10) throws {
        let button = app.buttons[identifier].firstMatch
        guard button.waitForExistence(timeout: timeout) else { throw LocalizedTourFailure("botão ausente: \(identifier)") }
        button.click()
    }

    private func wait(_ what: String, timeout: TimeInterval = 8, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { throw LocalizedTourFailure("tempo esgotado esperando \(what)") }
            pause(0.1)
        }
    }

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

    private func pasteFile(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
    }

    private static func isOn(_ button: XCUIElement) -> Bool {
        (button.value as? Int) == 1 || (button.value as? String) == "1"
    }

    private static func readingPDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Buvard-PDF.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw LocalizedTourFailure("não foi possível criar o PDF de teste")
        }
        let pages = [
            "Buvard — 01: Visual notes, checklists, folders and PDFs on a single board.",
            "Buvard — 02: Reading panel with outline, search and highlights.",
            "Buvard — 03: Ready for macOS in five languages.",
        ]
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(
                in: CGRect(x: 72, y: 72, width: 468, height: 648), withAttributes: [.font: NSFont.systemFont(ofSize: 18)]
            )
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        let titles = ["01 Overview", "02 Reading", "03 Languages"]
        let children: [[CFString: Any]] = titles.enumerated().map { index, title in
            [kCGPDFOutlineTitle: title, kCGPDFOutlineDestination: index + 1]
        }
        CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: children] as CFDictionary)
        context.closePDF()
        return url
    }
}
