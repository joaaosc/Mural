import XCTest

/// O XCTest é um cliente de acessibilidade, mas não um leitor de tela: com ele ligado, o mural monta inteiros só os cartões da área
/// visível, e os de fora ficam na árvore como elementos leves, com o mesmo rótulo. Para o teste (e para o Controle por Voz), um cartão
/// fora da tela continua existindo pelo título, e passa a ser o cartão de verdade, clicável, quando a rolagem chega a ele.
final class CanvasOffscreenCardsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Os cartões soltos do mural de exemplo (`SampleBoard`).
    private static let titles = [
        "The Cottage", "44th Street", "ACME Premises", "Design Philosophy", "Alpha", "Today", "Running list of stuff",
        "Things I need", "The idea is this", "Don't forget",
    ]

    /// Uma janela estreita (600 pt, o menor que o argumento de teste aceita) com o mural ampliado ao máximo: o mural de exemplo
    /// passa a não caber, e parte dele fica fora do recorte.
    @MainActor
    private func launchSmallBoard() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingWindowWidth", "600", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize(width: 600)
        openExampleBoardIfNeeded(in: app)
        let window = app.windows.firstMatch
        XCTAssertLessThan(window.frame.width, 700, "a janela deveria abrir estreita: \(window.frame)")
        restPointer(in: app)
        // Três passos de ⌘= (cinco levam ao teto, 250 %): o mural de exemplo ainda passa muito da janela, mas um cartão não a
        // cobre inteira, e sobra fundo vazio para arrastar o mural (no teto, um cartão de 600 pt enchia a janela de 600 pt).
        for _ in 0..<3 { app.typeKey("=", modifierFlags: .command) }
        waitForIdle(app)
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
        if sidebarButton.waitForExistence(timeout: 5), draftEntry.exists {
            sidebarButton.click()
            XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
        }
    }

    /// O ponteiro embaixo, no vazio: parado sobre uma pasta, ele abriria a prévia por cima dos vizinhos.
    @MainActor
    private func restPointer(in app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
    }

    /// Dá ao mural um instante para assentar depois de um zoom ou de uma rolagem (o recorte é refeito no quadro seguinte).
    @MainActor
    private func waitForIdle(_ app: XCUIApplication) {
        _ = app.scrollViews["board-canvas"].firstMatch.waitForExistence(timeout: 2)
        let settled = expectation(description: "assentar")
        settled.isInverted = true
        wait(for: [settled], timeout: 0.8)
    }

    /// Espera o elemento poder ser clicado, sem dormir um tempo fixo.
    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in element.exists && element.isHittable }, object: nil)
        return XCTWaiter.wait(for: [hittable], timeout: timeout) == .completed
    }

    /// Com a janela pequena, um cartão fora da tela existe pelo título, com o quadro fora da área visível; depois de rolar até ele,
    /// fica clicável e abre. Um cartão à vista segue clicável e abre.
    @MainActor
    func testOffscreenCardExistsAndOpensAfterScrolling() throws {
        let app = launchSmallBoard()
        let window = app.windows.firstMatch
        let canvas = app.scrollViews["board-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let back = app.buttons["Voltar"].firstMatch

        // Todos os cartões existem para o teste, à vista ou não.
        for title in Self.titles {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 5), "o cartão \(title) deveria existir")
        }
        let bounds = window.frame
        let frames = Self.titles.map { (title: $0, frame: app.buttons[$0].firstMatch.frame) }
        let away = frames.filter { !$0.frame.intersects(bounds) }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        func distance(_ frame: CGRect) -> CGFloat { hypot(frame.midX - center.x, frame.midY - center.y) }
        let far = try XCTUnwrap(
            away.max { distance($0.frame) < distance($1.frame) }, "algum cartão deveria ficar fora da janela: \(frames)")
        let farCard = app.buttons[far.title].firstMatch
        XCTAssertFalse(farCard.isHittable, "o cartão fora da janela não tem ponto de clique: \(far)")

        // Um cartão à vista abre ao clique.
        let near = try XCTUnwrap(
            frames.first { bounds.insetBy(dx: 40, dy: 80).contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) },
            "algum cartão deveria estar à vista: \(frames)")
        let nearCard = app.buttons[near.title].firstMatch
        XCTAssertTrue(waitUntilHittable(nearCard, timeout: 5), "o cartão à vista tem ponto de clique: \(near)")
        nearCard.hover()
        Thread.sleep(forTimeInterval: 0.3)
        nearCard.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique no cartão à vista o abre")
        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        restPointer(in: app)
        waitForIdle(app)

        // Arrasta o mural na direção do cartão de longe até ele ficar perto do meio da janela e poder ser clicado.
        var reached = false
        for _ in 0..<12 {
            let frame = farCard.frame
            if abs(frame.midX - center.x) < bounds.width / 4, abs(frame.midY - center.y) < bounds.height / 4 {
                reached = true
                break
            }
            let cards = Self.titles.map { app.buttons[$0].firstMatch.frame }
            try dragBoard(bringing: frame, avoiding: cards, in: window)
            restPointer(in: app)
            waitForIdle(app)
        }
        XCTAssertTrue(reached, "o arrasto deveria levar o cartão até perto do meio da janela: \(farCard.frame) em \(bounds)")
        XCTAssertTrue(waitUntilHittable(farCard, timeout: 5), "depois de rolar até ele, o cartão tem ponto de clique: \(farCard.frame)")
        farCard.hover()
        Thread.sleep(forTimeInterval: 0.3)
        farCard.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique no cartão que estava fora da tela o abre")
    }

    /// Na fixture de desempenho (406 elementos na raiz, um mural de 10 mil pontos de altura que abre no meio), a pasta do canto de
    /// cima, a milhares de pontos da janela, existe pelo título e com o quadro dela, mas é o elemento leve: sem o valor ("N itens")
    /// que só o cartão inteiro tem. Depois de o mural chegar a ela, vira o cartão inteiro, com o valor, e abre ao clique.
    @MainActor
    func testFarFixtureFolderIsLightUntilTheBoardReachesIt() throws {
        let app = launchFixture()
        let window = app.windows.firstMatch
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 20), "a pasta da fixture existe pelo título")
        waitForIdle(app)
        let bounds = window.frame
        // Mais de uma janela de distância: além de toda a folga de pré-carregamento do recorte.
        let surroundings = bounds.insetBy(dx: -bounds.width, dy: -bounds.height)
        XCTAssertFalse(folder.frame.intersects(surroundings), "a pasta abre longe: \(folder.frame)")
        XCTAssertFalse(folder.isHittable)
        XCTAssertEqual(folder.value as? String ?? "", "", "longe da janela, a pasta é o elemento leve, sem o valor do cartão")

        panFixtureFolderIntoView(folder, in: window)
        restPointer(in: app)
        waitForIdle(app)
        let detail = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (folder.value as? String ?? "").hasSuffix("itens") }, object: nil)
        let shown = XCTWaiter.wait(for: [detail], timeout: 5)
        XCTAssertEqual(shown, .completed, "à vista, a pasta é o cartão inteiro: \(String(describing: folder.value))")
        XCTAssertTrue(waitUntilHittable(folder, timeout: 5))
        folder.hover()
        Thread.sleep(forTimeInterval: 0.3)
        folder.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 10), "o clique na pasta a abre")
    }

    /// Arrasta o fundo do mural para trazer `target` (quadro na tela) para perto do meio da janela. O arrasto começa num ponto de
    /// fundo vazio, longe de `cards`, das barras de cima e de baixo; a roda sintética do XCTest não rola o mural.
    @MainActor
    private func dragBoard(bringing target: CGRect, avoiding cards: [CGRect], in window: XCUIElement) throws {
        let bounds = window.frame
        let allowed = CGRect(x: bounds.minX + 30, y: bounds.minY + 90, width: bounds.width - 60, height: bounds.height - 200)
        let wanted = CGVector(dx: bounds.midX - target.midX, dy: bounds.midY - target.midY)
        var best: (start: CGPoint, move: CGVector)?
        for y in stride(from: allowed.minY, through: allowed.maxY, by: 20) {
            for x in stride(from: allowed.minX, through: allowed.maxX, by: 20) {
                let start = CGPoint(x: x, y: y)
                guard !cards.contains(where: { $0.insetBy(dx: -12, dy: -12).contains(start) }) else { continue }
                let move = CGVector(
                    dx: min(max(wanted.dx, allowed.minX - x), allowed.maxX - x),
                    dy: min(max(wanted.dy, allowed.minY - y), allowed.maxY - y))
                if hypot(move.dx, move.dy) > hypot(best?.move.dx ?? 0, best?.move.dy ?? 0) { best = (start, move) }
            }
        }
        let drag = try XCTUnwrap(best, "nenhum ponto de fundo vazio na janela: \(cards)")
        let start = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: drag.start.x - bounds.minX, dy: drag.start.y - bounds.minY))
        start.click(forDuration: 0.1, thenDragTo: start.withOffset(drag.move))
    }

    /// Abre a fixture de 2.000 cartões (biblioteca isolada de desempenho) na janela padrão, com a barra lateral fechada.
    @MainActor
    private func launchFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-manualTesting", "-performanceFixture",
        ]
        app.launchInPortuguese()
        app.activate()
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 2) {
            let fixtureEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(fixtureEntry.waitForExistence(timeout: 20), "o mural da fixture deveria aparecer na barra lateral")
            fixtureEntry.click()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 20), "a fixture deveria abrir")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        if sidebarButton.waitForExistence(timeout: 5), app.descendants(matching: .any)["welcome-draft-entry"].firstMatch.exists {
            sidebarButton.click()
        }
        restPointer(in: app)
        return app
    }

    /// Arrasta o fundo do mural até a pasta solta da fixture ficar perto do canto de cima à esquerda da janela (a mesma conta de
    /// `MuralUITests`): cada arrasto começa num fundo vazio, entre as colunas de cartões soltos da fixture (a cada 760 pt, a partir
    /// de 24) e abaixo da primeira linha. Conta com o mural no zoom 1.
    @MainActor
    private func panFixtureFolderIntoView(_ folder: XCUIElement, in window: XCUIElement) {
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

    /// Deixa o mural de exemplo aberto e parado por 30 s na janela pequena, para medir a memória do app de outro terminal
    /// (`footprint`). Só roda com `TEST_RUNNER_MURAL_FOOTPRINT=1`.
    @MainActor
    func testHoldSmallExampleBoardForFootprint() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MURAL_FOOTPRINT"] == "1", "medição: rode com TEST_RUNNER_MURAL_FOOTPRINT=1")
        let app = launchSmallBoard()
        hold(app)
    }

    /// O mesmo com a fixture de desempenho (406 elementos na raiz) na janela padrão. Só roda com `TEST_RUNNER_MURAL_FOOTPRINT=1`.
    @MainActor
    func testHoldPerformanceFixtureForFootprint() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MURAL_FOOTPRINT"] == "1", "medição: rode com TEST_RUNNER_MURAL_FOOTPRINT=1")
        hold(launchFixture())
    }

    @MainActor
    private func hold(_ app: XCUIApplication) {
        waitForIdle(app)
        let held = expectation(description: "mural parado")
        held.isInverted = true
        wait(for: [held], timeout: 30)
        XCTAssertTrue(app.scrollViews["board-canvas"].firstMatch.exists, "o mural seguiu aberto durante a espera")
    }
}
