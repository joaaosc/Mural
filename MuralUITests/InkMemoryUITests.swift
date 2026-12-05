import XCTest

/// A memória da camada de tinta onde ela pesa mais: o mural ampliado ao máximo (250 %), em que cada ponto do mural vira mais
/// pixels, e a janela grande com o mural reduzido, em que a região desenhada cresce com a janela. Usa a fixture de desempenho
/// com 500 traços (ou `TEST_RUNNER_MURAL_PERF_STROKES`). Só roda com `TEST_RUNNER_MURAL_PERF=1`.
final class InkMemoryUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
    }

    private var strokes: Int {
        Int(ProcessInfo.processInfo.environment["MURAL_PERF_STROKES"] ?? "") ?? 500
    }

    /// Ampliado a 250 % por cima da tinta, rolando de um lado ao outro.
    @MainActor
    func testInkMemoryZoomedIn() throws {
        let (app, window) = launchFixtureAtInk()
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTClockMetric()], options: options) {
            // Cinco passos de ⌘= levam de 100 % ao teto (250 %); a rolagem passa pela tinta; cinco de ⌘− voltam.
            for _ in 0..<5 { app.typeKey("=", modifierFlags: .command) }
            waitForIdle(app)
            window.swipeLeft()
            window.swipeUp()
            window.swipeRight()
            window.swipeDown()
            waitForIdle(app)
            for _ in 0..<5 { app.typeKey("-", modifierFlags: .command) }
            waitForIdle(app)
        }
    }

    /// A janela ocupando a tela, com o mural reduzido ao mínimo (40 %) por cima da tinta.
    @MainActor
    func testInkMemoryLargeWindowZoomedOut() throws {
        let (app, window) = launchFixtureAtInk()
        let before = window.frame
        func grew() -> Bool {
            let grown = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    window.frame.width > before.width + 10 || window.frame.height > before.height + 10
                },
                object: nil)
            return XCTWaiter.wait(for: [grown], timeout: 3) == .completed
        }
        fillScreen(app)
        if !grew() {
            // Sem o item do menu: arrasta o canto de baixo, à direita, até onde a tela deixar.
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
            corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: 900, dy: 700)))
            _ = grew()
        }
        let size = XCTAttachment(string: "janela: \(before.size) -> \(window.frame.size)")
        size.lifetime = .keepAlways
        add(size)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTClockMetric()], options: options) {
            for _ in 0..<6 { app.typeKey("-", modifierFlags: .command) }
            waitForIdle(app)
            window.swipeUp()
            window.swipeDown()
            waitForIdle(app)
            for _ in 0..<6 { app.typeKey("=", modifierFlags: .command) }
            waitForIdle(app)
        }
    }

    // MARK: Apoio

    /// Abre a fixture de 2.000 cartões com a tinta e arrasta o mural até a pasta solta, perto da qual ficam os traços.
    @MainActor
    private func launchFixtureAtInk() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES",
            "-manualTesting", "-performanceFixture",
            "-performanceStrokes", "\(strokes)",
        ]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 2) {
            let fixtureEntry = app.buttons["welcome-draft-entry"].firstMatch
            XCTAssertTrue(fixtureEntry.waitForExistence(timeout: 20), "o mural da fixture deveria aparecer na barra lateral")
            fixtureEntry.click()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 20), "a fixture deveria abrir antes da medição")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        if sidebarButton.waitForExistence(timeout: 5), app.buttons["welcome-draft-entry"].firstMatch.exists {
            sidebarButton.click()
        }
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        panFolderIntoView(folder, in: window)
        let count = app.scrollViews["board-canvas"].firstMatch.value as? String
        XCTAssertEqual(count, strokes == 1 ? "1 traço" : "\(strokes) traços", "a fixture deveria abrir com a tinta pedida")
        return (app, window)
    }

    /// Janela › Preencher (ou Zoom, nos sistemas que ainda o chamam assim).
    @MainActor
    private func fillScreen(_ app: XCUIApplication) {
        let menuBar = app.menuBars.firstMatch
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let windowMenu = app.menuBars.menuBarItems["Janela"].firstMatch
        guard windowMenu.waitForExistence(timeout: 5) else { return }
        windowMenu.click()
        for title in ["Preencher", "Zoom", "Ampliar"] {
            let item = windowMenu.menuItems[title].firstMatch
            if item.exists, item.isEnabled {
                item.click()
                return
            }
        }
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Dá ao mural um instante para assentar depois de um zoom ou de uma rolagem: o mural responde e a camada de tinta é
    /// redesenhada no zoom novo antes do passo seguinte.
    @MainActor
    private func waitForIdle(_ app: XCUIApplication) {
        _ = app.scrollViews["board-canvas"].firstMatch.waitForExistence(timeout: 2)
        let settled = expectation(description: "assentar")
        settled.isInverted = true
        wait(for: [settled], timeout: 0.8)
    }

    /// Arrasta o mural até a pasta solta da fixture ficar perto do canto de cima, à esquerda (como em `MuralUITests`).
    @MainActor
    private func panFolderIntoView(_ folder: XCUIElement, in window: XCUIElement) {
        let bounds = window.frame
        let target = CGPoint(x: bounds.minX + 160, y: bounds.minY + 200)
        for _ in 0..<20 {
            let frame = folder.frame
            let missing = CGVector(dx: target.x - frame.minX, dy: target.y - frame.minY)
            if abs(missing.dx) < 40 && abs(missing.dy) < 40 { break }
            // Onde fica, na tela, o ponto (0, 0) do mural: a pasta está em (24, 24).
            let origin = CGPoint(x: frame.minX - 24, y: frame.minY - 24)
            var startX = bounds.minX + 80
            while startX < bounds.maxX - 80 {
                let column = (startX - origin.x - 24).truncatingRemainder(dividingBy: 760)
                if (300...700).contains(column < 0 ? column + 760 : column) { break }
                startX += 20
            }
            let startY = min(max(bounds.minY + 150, origin.y + 300), bounds.maxY - 150)
            let dx = max(bounds.minX + 40 - startX, min(bounds.maxX - 40 - startX, missing.dx))
            let dy = max(bounds.minY + 120 - startY, min(bounds.maxY - 120 - startY, missing.dy))
            let start = window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: startX - bounds.minX, dy: startY - bounds.minY))
            start.click(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
        }
        XCTAssertTrue(folder.isHittable, "a pasta da fixture deveria ficar à vista depois de arrastar o mural: \(folder.frame)")
    }
}
