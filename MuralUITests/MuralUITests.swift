import AVFoundation
import AppKit
import XCTest

/// Abre o app de verdade com um mural de teste (pasta própria dentro do contêiner).
final class MuralUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Quanto segurar o ponteiro sobre uma pasta antes de soltar o cartão: a pasta aceita na hora, então basta o arrasto
    /// assentar, mais curto que os ~0,6 s de quem solta à mão.
    private static let folderHold: TimeInterval = 0.3

    @MainActor
    private func launch(_ argument: String = "-uiTesting", preferences: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // Ignora o estado salvo de execuções anteriores (janelas de testes antigos). O par vem
        // primeiro: depois de "-uiTesting", o macOS o leria como valor daquele argumento.
        // `preferences` são pares "-chave", "valor" que valem como preferências só nesta execução.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", argument] + preferences
        app.launchInPortuguese()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        // A janela de teste abre sempre grande; se vier menor, o aviso mostra o quadro (ver `assertDefaultWindowSize`).
        app.assertDefaultWindowSize()
        // O ponteiro herdado do teste anterior pode passar por uma pasta a caminho do próximo
        // clique e abrir a prévia por cima dos cartões vizinhos: começa sempre embaixo, no vazio.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    /// Clica depois de o ponteiro assentar, como uma pessoa: o clique no mesmo instante em que o ponteiro chega à pasta pode se perder
    /// enquanto a prévia dela abre.
    @MainActor
    private func clickAfterHover(_ element: XCUIElement) {
        element.hover()
        Thread.sleep(forTimeInterval: 0.3)
        element.click()
    }

    /// Uma cor do menu aberto. Os menus Cartão › Cor e Desenhar › Cor, na barra de menus, têm os mesmos nomes e vêm antes na
    /// árvore de acessibilidade; fechados, ficam com quadro vazio (e o de Desenhar fica habilitado com o mural aberto). Só o
    /// item do menu aberto tem quadro na tela, então a busca espera por um que possa ser clicado.
    @MainActor
    private func openMenuColor(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let query = app.menuItems.matching(NSPredicate(format: "title == %@ AND isEnabled == true", name))
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if let shown = query.allElementsBoundByIndex.first(where: { $0.isHittable }) { return shown }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return query.firstMatch
    }

    /// Abre o corpus estrutural de 2.000 cartões na biblioteca isolada de performance.
    /// Diferentemente de `launch()`, não passa `-uiTesting`: esse argumento recriaria a
    /// biblioteca pequena dos testes funcionais e deixaria a medição sem carga representativa.
    /// - Parameter strokes: traços de tinta sintéticos na fixture (`-performanceStrokes`); sem eles, a fixture de antes.
    @MainActor
    private func launchPerformanceFixture(strokes: Int = 0) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments =
            [
                "-ApplePersistenceIgnoreState", "YES",
                "-manualTesting", "-performanceFixture",
            ] + (strokes > 0 ? ["-performanceStrokes", "\(strokes)"] : [])
            // Teste A/B de medição: argumentos extras de lançamento (TEST_RUNNER_MURAL_PERF_ARGS="-chave valor ...").
            + (ProcessInfo.processInfo.environment["MURAL_PERF_ARGS"]?.split(separator: " ").map(String.init) ?? [])
        app.launchInPortuguese()
        app.activate()
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 2) {
            // A raiz recém-criada entra pelo caminho legado do bootstrap e é publicada como
            // o rascunho inicial; o conteúdo desse rascunho é a fixture, não o SampleBoard.
            let fixtureEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(
                fixtureEntry.waitForExistence(timeout: 20),
                "o mural da fixture deveria aparecer na barra lateral"
            )
            fixtureEntry.click()
        }
        XCTAssertTrue(
            folder.waitForExistence(timeout: 20),
            "a fixture de 2.000 cartões deveria abrir antes da medição"
        )
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        if sidebarButton.waitForExistence(timeout: 5), app.descendants(matching: .any)["welcome-draft-entry"].firstMatch.exists {
            sidebarButton.click()
        }
        return app
    }

    /// Mede o processo do app, não o runner do XCTest. Cada iteração termina no mesmo
    /// nível de zoom e alterna as duas direções para reduzir deriva entre amostras.
    @MainActor
    func testPerformanceFixtureScrollAndZoom() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        measureScrollAndZoom(app: app, window: window)
    }

    /// O mesmo perfil de `testPerformanceFixtureScrollAndZoom`, com traços de tinta sintéticos (500, ou
    /// `TEST_RUNNER_MURAL_PERF_STROKES`; 0 serve de controle no mesmo lugar do mural). A tinta da fixture fica no alto do mural,
    /// perto da pasta solta: o mural é arrastado até lá antes de medir, e a rolagem e o zoom passam por cima dos traços.
    @MainActor
    func testPerformanceFixtureScrollAndZoomWithInk() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let strokes = Int(ProcessInfo.processInfo.environment["MURAL_PERF_STROKES"] ?? "") ?? 500
        let app = launchPerformanceFixture(strokes: strokes)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        panFixtureFolderIntoView(folder, in: window)
        XCTAssertEqual(
            app.scrollViews["board-canvas"].firstMatch.value as? String, strokes == 1 ? "1 traço" : "\(strokes) traços",
            "a fixture deveria abrir com a tinta pedida")
        measureScrollAndZoom(app: app, window: window)
    }

    /// Desenha 30 traços de cerca de 60 pontos com o lápis sobre o mural de 2.000 cartões com 500 traços, e mede o relógio, a
    /// CPU, a memória e os engasgos do app. Cada arrasto leva ~1 s (a velocidade do XCTest é em pixels por segundo: 240 numa
    /// tela Retina são 120 pontos por segundo).
    @MainActor
    func testDrawingStrokesPerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture(strokes: 500)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        panFixtureFolderIntoView(folder, in: window)
        app.typeKey("p", modifierFlags: [])

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
                XCTHitchMetric(application: app),
            ],
            options: options
        ) {
            for index in 0..<30 {
                // Seis colunas e cinco linhas espalhadas pela janela, longe das bordas e da barra de baixo.
                let start = window.coordinate(
                    withNormalizedOffset: CGVector(
                        dx: 0.08 + Double(index % 6) * 0.13, dy: 0.2 + Double(index / 6) * 0.12))
                // Shift ao soltar mantém o lápis ligado; sem ele a ferramenta voltaria ao ponteiro depois do primeiro traço.
                XCUIElement.perform(withKeyModifiers: .shift) {
                    start.click(
                        forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 110, dy: 50)),
                        withVelocity: XCUIGestureVelocity(240), thenHoldForDuration: 0.05)
                }
            }
        }

        // O `measure` pode rodar o bloco uma vez a mais que as iterações medidas: cada rodada soma 30 traços, um por arrasto.
        let value = app.scrollViews["board-canvas"].firstMatch.value as? String ?? ""
        let drawn = (Int(value.split(separator: " ").first ?? "") ?? 0) - 500
        XCTAssertTrue(
            drawn >= 30 * options.iterationCount && drawn.isMultiple(of: 30), "cada arrasto deveria virar um traço: \(value)")
    }

    /// A memória com o mural reduzido ao zoom mínimo por cima da tinta (500 traços, ou `TEST_RUNNER_MURAL_PERF_STROKES`; 0 é o
    /// controle). Com o mural reduzido, a região visível em pontos do mural cresce: é onde uma camada de tinta medida em pontos do
    /// mural, e não da tela, pesava centenas de megabytes.
    @MainActor
    func testPerformanceFixtureZoomOutWithInk() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let strokes = Int(ProcessInfo.processInfo.environment["MURAL_PERF_STROKES"] ?? "") ?? 500
        let app = launchPerformanceFixture(strokes: strokes)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        panFixtureFolderIntoView(folder, in: window)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [XCTMemoryMetric(application: app), XCTClockMetric(), XCTHitchMetric(application: app)], options: options
        ) {
            // Seis passos de ⌘− chegam ao zoom mínimo (40 %); a rolagem passa pela tinta lá; seis de ⌘= voltam.
            for _ in 0..<6 { app.typeKey("-", modifierFlags: .command) }
            Thread.sleep(forTimeInterval: 1)
            window.swipeUp()
            window.swipeDown()
            Thread.sleep(forTimeInterval: 1)
            for _ in 0..<6 { app.typeKey("=", modifierFlags: .command) }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Rola e muda o zoom do mural três vezes por iteração, medindo o processo do app. Cada iteração termina no mesmo nível de
    /// zoom e alterna as duas direções para reduzir deriva entre amostras.
    @MainActor
    private func measureScrollAndZoom(app: XCUIApplication, window: XCUIElement) {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
                XCTStorageMetric(application: app),
                XCTHitchMetric(application: app),
            ],
            options: options
        ) {
            for _ in 0..<3 {
                window.swipeUp()
                window.swipeDown()
                app.typeKey("=", modifierFlags: .command)
                app.typeKey("-", modifierFlags: .command)
            }
        }
    }

    /// Mede o mural de 2.000 cartões ao entrar e sair da prévia de uma pasta. Ao sair, todos os cartões esmaecidos voltam
    /// ao destaque no mesmo quadro: é onde um cartão recriado (miniatura recarregada, estado perdido) vira atraso visível.
    @MainActor
    func testFolderHoverLeavePerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        // Geometria mínima: a pasta para a ~160 pt da borda esquerda e o ponto vazio fica 380 pt à direita do centro dela
        // (largura de pasta ~200 pt): 160 + 100 + 380 + folga = 700 pt. O fundo rola (altura − ~270) pt por arrasto, em até
        // 20 arrastos, e a fixture abre a ~5,4 mil pt da pasta (metade do mural de ~10,8 mil pt): (altura − 270) × 20 ≥ 5.400
        // pede 540 pt de altura; com o ponto vazio 320 pt abaixo do centro da pasta (a ~200 pt do topo), 600 pt.
        let minimumWindowSize = CGSize(width: 700, height: 600)
        let windowSize = app.windows.firstMatch.frame.size
        if windowSize.width < minimumWindowSize.width || windowSize.height < minimumWindowSize.height {
            let found = "\(Int(windowSize.width))×\(Int(windowSize.height))"
            let needed = "\(Int(minimumWindowSize.width))×\(Int(minimumWindowSize.height))"
            throw XCTSkip("janela de \(found) pt menor que o mínimo de \(needed) pt que os pontos fixos da medição exigem")
        }
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        panFixtureFolderIntoView(folder, in: app.windows.firstMatch)
        // Pontos fixos na janela, calculados uma vez: resolver o botão da pasta a cada passagem pediria ao app a árvore de
        // acessibilidade dos 2.000 cartões, e esse custo entraria na medição.
        let window = app.windows.firstMatch
        let corner = window.coordinate(withNormalizedOffset: .zero)
        let folderCenter = CGVector(dx: folder.frame.midX - window.frame.minX, dy: folder.frame.midY - window.frame.minY)
        let folderSpot = corner.withOffset(folderCenter)
        // Os pontos acertam a pasta e o vazio: a prévia (o contêiner dela, com os nove filhos mais novos) abre e some ao sair.
        let peek = app.descendants(matching: .any).matching(identifier: "folder-peek").firstMatch
        folderSpot.hover()
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "a prévia da pasta deveria abrir com o ponteiro em cima")
        // O vazio é derivado do quadro da prévia, que escolhe a forma e o lado conforme o espaço: 40 pt além da borda dela
        // que está longe da pasta, na altura de uma linha de baixo da pasta (320 pt abaixo do centro, onde a fixture não tem
        // cartões); se não couber na janela desse lado, 40 pt além da outra borda.
        let peekFrame = settledFrame(of: peek)
        let peekArea = peekFrame.insetBy(dx: -20, dy: -20)
        let emptyY = window.frame.minY + folderCenter.dy + 320
        let candidates = [CGPoint(x: peekFrame.maxX + 40, y: emptyY), CGPoint(x: peekFrame.minX - 40, y: emptyY)]
        let inside = window.frame.insetBy(dx: 20, dy: 20)
        let emptyPoint = try XCTUnwrap(
            candidates.first { inside.contains($0) && !peekArea.contains($0) },
            "nenhum ponto vazio dentro da janela \(window.frame) fora da prévia \(peekFrame)")
        XCTAssertFalse(peekArea.contains(emptyPoint), "o ponto vazio está fora da prévia: \(emptyPoint), prévia \(peekFrame)")
        XCTAssertTrue(window.frame.contains(emptyPoint), "e dentro da janela: \(emptyPoint), janela \(window.frame)")
        let emptySpot = corner.withOffset(CGVector(dx: emptyPoint.x - window.frame.minX, dy: emptyPoint.y - window.frame.minY))
        emptySpot.hover()
        XCTAssertTrue(peek.waitForNonExistence(timeout: 5), "a prévia da pasta deveria fechar com o ponteiro fora")

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
                XCTHitchMetric(application: app),
            ],
            options: options
        ) {
            for _ in 0..<10 {
                folderSpot.hover()
                Thread.sleep(forTimeInterval: 0.4)
                emptySpot.hover()
                Thread.sleep(forTimeInterval: 0.4)
            }
        }

        // O `measure` não confere cada ciclo; um ciclo extra garante que a prévia continuava abrindo ao fim da medição.
        folderSpot.hover()
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "a prévia da pasta deveria continuar abrindo depois da medição")
        emptySpot.hover()
    }

    /// Mede o arrastar da roda de cor e dos controles do tema próprio, com o mural de 2.000 cartões aberto atrás: o app
    /// acompanha o arrasto, e cada passo refaz as cores da janela inteira. Usa o popover de tema da barra: nos Ajustes o editor
    /// fica abaixo da dobra do formulário, e o arrasto caía fora da janela. Só mede; o mural volta ao tema padrão ao fim.
    @MainActor
    func testCustomThemeDragPerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let themeButton = app.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(themeButton.waitForExistence(timeout: 10), "a barra tem o botão de tema")
        themeButton.click()
        let custom = app.buttons["theme-custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5), "o popover termina em Personalizado…")
        // O tema próprio fica no mural da fixture: o padrão volta ao fim da medição e, se ela falhar no meio, pelo desmonte.
        @MainActor func restoreDefaultTheme() {
            guard app.state != .notRunning else { return }
            let reset = app.buttons["Usar o padrão do app"].firstMatch
            if reset.exists, reset.isHittable { reset.click() }
        }
        addTeardownBlock { @MainActor in restoreDefaultTheme() }
        custom.click()
        let wheel = app.descendants(matching: .any)["theme-custom-wheel"].firstMatch
        let hue = app.descendants(matching: .any)["theme-custom-hue"].firstMatch
        let depth = app.descendants(matching: .any)["theme-custom-depth"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "a roda de cor aparece com o tema próprio")
        XCTAssertTrue(hue.exists && depth.exists, "e os controles de matiz e de profundidade")
        // Só arrasta com os três à vista: um ponto fora do popover cairia em outra janela, até de outro app.
        XCTAssertTrue(wheel.isHittable && hue.isHittable && depth.isHittable, "os controles do tema próprio estão à vista no popover")
        // Pontos calculados uma vez (resolver o elemento a cada passo pediria a árvore de acessibilidade durante a medição).
        func spot(_ element: XCUIElement, _ x: CGFloat, _ y: CGFloat = 0.5) -> XCUICoordinate {
            element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        let wheelLeft = spot(wheel, 0.2)
        let wheelRight = spot(wheel, 0.8)
        let hueLeft = spot(hue, 0.1)
        let hueRight = spot(hue, 0.9)
        let depthLeft = spot(depth, 0.1)
        let depthRight = spot(depth, 0.9)
        let slowly = XCUIGestureVelocity(30)

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
                XCTHitchMetric(application: app),
            ],
            options: options
        ) {
            wheelLeft.click(forDuration: 0.1, thenDragTo: wheelRight, withVelocity: slowly, thenHoldForDuration: 0.5)
            wheelRight.click(forDuration: 0.1, thenDragTo: wheelLeft, withVelocity: slowly, thenHoldForDuration: 0.1)
            hueLeft.click(forDuration: 0.1, thenDragTo: hueRight, withVelocity: slowly, thenHoldForDuration: 0.1)
            hueRight.click(forDuration: 0.1, thenDragTo: hueLeft, withVelocity: slowly, thenHoldForDuration: 0.1)
            depthLeft.click(forDuration: 0.1, thenDragTo: depthRight, withVelocity: slowly, thenHoldForDuration: 0.1)
            depthRight.click(forDuration: 0.1, thenDragTo: depthLeft, withVelocity: slowly, thenHoldForDuration: 0.1)
        }
        restoreDefaultTheme()
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Mede o mural de 2.000 cartões aberto e parado: CPU, memória e relógio de 15 s sem tocar no app. A espera usa um
    /// `XCTWaiter` com prazo (sem consultar a árvore de acessibilidade, que pesaria na medição).
    @MainActor
    func testIdleFixturePerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        XCTAssertTrue(app.buttons["Fixture Folder 1"].firstMatch.waitForExistence(timeout: 20), "o mural da fixture deveria estar aberto")
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app),
            ],
            options: options
        ) {
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "repouso")], timeout: 15)
        }
    }

    /// Abre e fecha a barra lateral (⌃⌘S) 10 vezes com o mural de 2.000 cartões na frente: o atraso relatado ao mostrar e
    /// esconder a barra. A espera fixa cobre a animação (0,25 s) sem consultar a árvore de acessibilidade dos cartões, que
    /// pesaria na medição; o relógio inclui as esperas, e o que compara versões é a CPU, os engasgos e o marco
    /// "Alternar barra lateral".
    @MainActor
    func testSidebarTogglePerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTHitchMetric(application: app),
                XCTOSSignpostMetric(subsystem: "com.joaocosta.Mural", category: "Interação", name: "Alternar barra lateral"),
            ],
            options: options
        ) {
            for _ in 0..<10 {
                app.typeKey("s", modifierFlags: [.command, .control])
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
    }

    /// Alterna 6 vezes (⌃Tab) entre o mural de 2.000 cartões e um mural novo e vazio. Cada troca recria o canvas da aba e
    /// restaura a posição: o marco "Restaurar canvas" diz quanto isso demora (antes da correção, o "Restaurando mural…" só
    /// saía pelo relógio de 2 s). A espera de 2,5 s cobre o pior caso antigo, para as duas versões medirem o mesmo trabalho.
    @MainActor
    func testTabSwitchPerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        let newBoard = app.buttons["new-board-button"].firstMatch
        XCTAssertTrue(newBoard.waitForExistence(timeout: 5), "o + fica na barra da janela")
        newBoard.click()
        let name = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Mural leve\r")
        let lightTab = app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", "Mural leve"))
        XCTAssertTrue(lightTab.firstMatch.waitForExistence(timeout: 10), "o mural novo abre numa aba")
        Thread.sleep(forTimeInterval: 2.5)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTHitchMetric(application: app),
                XCTOSSignpostMetric(subsystem: "com.joaocosta.Mural", category: "Restauração", name: "Restaurar canvas"),
            ],
            options: options
        ) {
            for _ in 0..<6 {
                app.typeKey(.tab, modifierFlags: .control)
                Thread.sleep(forTimeInterval: 2.5)
            }
        }
    }

    /// Entra e sai da pasta da fixture 5 vezes (clique depois de passar o ponteiro, Esc): o travamento relatado ao entrar e
    /// sair de pasta. Ponto fixo calculado uma vez (consultar o botão a cada volta pediria a árvore dos 2.000 cartões); o
    /// relógio inclui as esperas, e o que compara versões é a CPU e os engasgos.
    @MainActor
    func testFolderOpenClosePerformance() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_PERF"] == "1",
            "medição de desempenho: rode com TEST_RUNNER_MURAL_PERF=1"
        )
        let app = launchPerformanceFixture()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        panFixtureFolderIntoView(folder, in: window)
        let folderSpot = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: folder.frame.midX - window.frame.minX, dy: folder.frame.midY - window.frame.minY))
        let back = app.buttons["Voltar"].firstMatch
        folderSpot.hover()
        Thread.sleep(forTimeInterval: 0.3)
        folderSpot.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "o clique abre a pasta")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Esc volta ao mural")
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [XCTClockMetric(), XCTCPUMetric(application: app), XCTHitchMetric(application: app)],
            options: options
        ) {
            for _ in 0..<5 {
                folderSpot.hover()
                Thread.sleep(forTimeInterval: 0.3)
                folderSpot.click()
                Thread.sleep(forTimeInterval: 1.5)
                app.typeKey(.escape, modifierFlags: [])
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
        // O `measure` não confere cada volta; uma volta extra garante que a pasta continuava abrindo ao fim da medição.
        folderSpot.click()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "a pasta deveria continuar abrindo depois da medição")
    }

    /// Arrasta o fundo do mural até a pasta solta da fixture ficar perto do canto de cima à esquerda da janela. A fixture
    /// abre no meio de um mural de 10 mil pontos de altura e a pasta mora no canto de cima à esquerda; a roda sintética do
    /// XCTest não rola este mural e o gesto de deslizar tem inércia demais para parar num ponto.
    ///
    /// Cada arrasto começa num fundo vazio: entre as colunas de cartões soltos da fixture (a cada 760 pt, a partir de 24) e
    /// abaixo da primeira linha, a única com cartões fora dessas colunas. Conta com o mural no zoom 1.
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

    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }

        // Sem abas, a janela abre com a barra lateral de murais à mostra.
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        // O mural pode ter sido esvaziado na execução anterior (`-uiTestingKeep`, testes de foto): ele abre sem a pasta do exemplo.
        let canvas = app.scrollViews["board-canvas"].firstMatch
        let openedBoard = NSPredicate { _, _ in exampleCard.exists || back.exists || canvas.exists }
        let expectation = XCTNSPredicateExpectation(predicate: openedBoard, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 10),
            .completed,
            "o rascunho de exemplo deveria abrir no mural"
        )
        // Sem abas, a barra lateral abre sozinha; fechada pelo botão dela, o mural volta a ocupar a janela
        // inteira, que é o que os testes de posição e zoom medem.
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5), "o botão da barra lateral fica ao lado dos semáforos")
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    @MainActor
    func testBoardOpensFolderAndGoesBack() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10), "a pasta de exemplo deveria estar no mural")
        XCTAssertFalse(app.buttons["Voltar"].exists, "no mural não há para onde voltar")

        // Um filtro ligado no mural não deve atravessar para dentro da pasta.
        app.buttons["Pastas"].firstMatch.click()
        XCTAssertTrue(app.buttons["Pastas"].firstMatch.isSelected)

        clickAfterHover(folder)
        let back = app.buttons["Voltar"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Meeting Notes – Andrea and Jasmine"].exists, "cartão de dentro da pasta")
        // Pastas também guardam pastas: o filtro existe aqui, mas começa desligado.
        XCTAssertFalse(app.buttons["Pastas"].firstMatch.isSelected, "o filtro do mural não entra na pasta")
        XCTAssertFalse(app.buttons["Notas"].firstMatch.isSelected, "cada nível começa sem filtro")

        // Os detalhes da pasta ficam no botão de informação.
        app.buttons["Informações da pasta"].firstMatch.click()
        let tag = app.staticTexts["CLIENT 001"]
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "etiqueta no popover")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(tag.waitForNonExistence(timeout: 5), "Esc fecha o popover")
        XCTAssertTrue(back.exists, "e não sai da pasta")

        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    }

    /// Com o Teclado Completo, voltar de um cartão aberto com o mouse deixava o contorno de foco nele, como se estivesse marcado.
    @MainActor
    func testFocusRingFollowsOnlyTheKeyboard() throws {
        try XCTSkipUnless(NSApplication.shared.isFullKeyboardAccessEnabled, "sem o Teclado Completo os cartões não recebem foco")
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        // A referência é o cartão antes de qualquer foco: o contorno é o que aparece na borda além dela.
        let reference = try borderCapture(of: folder, in: app, named: "anel-referencia")

        clickAfterHover(folder)
        let back = app.buttons["Voltar"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        let afterMouse = try borderCapture(of: folder, in: app, named: "anel-depois-do-mouse")
        XCTAssertFalse(Self.ringAppears(from: reference, to: afterMouse), "voltar com o mouse não deixa contorno")

        // Voltar com o mouse não deixa contorno; andar com Tab chega ao cartão e mostra o contorno.
        var reachedByTab = false
        for _ in 0..<24 {
            app.typeKey(.tab, modifierFlags: [])
            if hasKeyboardFocus(folder) {
                reachedByTab = true
                break
            }
        }
        XCTAssertTrue(reachedByTab, "Tab chega ao cartão")
        let afterTab = try borderCapture(of: folder, in: app, named: "anel-depois-do-tab")
        XCTAssertTrue(Self.ringAppears(from: reference, to: afterTab), "com Tab o contorno aparece")

        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).click()
        let afterClick = try borderCapture(of: folder, in: app, named: "anel-depois-do-clique")
        XCTAssertFalse(Self.ringAppears(from: reference, to: afterClick), "o clique apaga o contorno")
    }

    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Captura o cartão com o ponteiro longe dele (o passar do ponteiro muda a pasta) e anexa a imagem ao resultado: a falha
    /// mostra se o contorno não apareceu ou se a leitura é que não o achou. O contorno fica fora da árvore de acessibilidade.
    @MainActor
    private func borderCapture(of element: XCUIElement, in app: XCUIApplication, named name: String) throws -> NSBitmapImageRep {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        Thread.sleep(forTimeInterval: 1)
        let screenshot = element.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return try XCTUnwrap(NSBitmapImageRep(data: screenshot.pngRepresentation))
    }

    /// O contorno de foco (2 pt na cor de destaque, por dentro da borda do cartão) apareceu: na faixa de 6 px junto à borda,
    /// pixels saturados que não eram assim na referência. Comparar com a referência, e não procurar cor saturada solta, evita
    /// confundir o contorno com as cores da própria pasta.
    static func ringAppears(from reference: NSBitmapImageRep, to current: NSBitmapImageRep) -> Bool {
        let width = min(reference.pixelsWide, current.pixelsWide)
        let height = min(reference.pixelsHigh, current.pixelsHigh)
        let band = 6
        guard width > 2 * band, height > 2 * band else { return false }
        var changed = 0
        var total = 0
        for y in stride(from: band, to: height - band, by: 2) {
            for x in Array(0..<band) + Array((width - band)..<width) {
                total += 1
                guard let now = current.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                    let before = reference.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
                else { continue }
                let difference =
                    abs(now.redComponent - before.redComponent) + abs(now.greenComponent - before.greenComponent)
                    + abs(now.blueComponent - before.blueComponent)
                if now.saturationComponent > 0.5 && difference > 0.3 { changed += 1 }
            }
        }
        // O contorno ocupa toda a borda: uma parte grande da faixa muda, e não um punhado de pixels de sombra.
        return total > 0 && Double(changed) / Double(total) > 0.1
    }

    /// Digitar na folha de texto livre não pode apagar os espaços: o aparo só vale ao confirmar.
    @MainActor
    func testFreeTextKeepsTypedSpaces() throws {
        let app = launch()
        let button = app.buttons["Texto livre"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "o botão Texto livre deveria estar na barra de criação")
        button.click()
        let editor = app.sheets.firstMatch.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "a folha do texto livre deveria abrir")
        editor.click()
        editor.typeText("duas palavras e fim ")
        XCTAssertEqual(editor.value as? String, "duas palavras e fim ", "o campo mantém os espaços digitados")
        app.sheets.firstMatch.buttons["Salvar"].click()
        XCTAssertTrue(
            app.descendants(matching: .any)["duas palavras e fim"].firstMatch.waitForExistence(timeout: 5),
            "o texto criado mostra os espaços internos, sem o espaço final")
    }

    @MainActor
    func testPhotosButtonAppearsOnBoardAndInsideFolder() throws {
        let app = launch()
        let photosButton = app.buttons["photos-import-button"].firstMatch
        XCTAssertTrue(photosButton.waitForExistence(timeout: 10), "o botão Fotos deveria aparecer no mural")

        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10), "a pasta de exemplo deveria estar no mural")
        clickAfterHover(folder)

        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.buttons["photos-import-button"].firstMatch.waitForExistence(timeout: 5),
            "o botão Fotos deveria continuar disponível dentro da pasta"
        )
    }

    /// Abre o rascunho de exemplo numa janela de `width` pt (a barra de criação perde os títulos, ficando só com ícones, quando os botões não cabem).
    @MainActor
    private func launchNarrow(width: Int, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"] + extra + ["-uiTestingWindowWidth", "\(width)", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        return app
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Com a janela estreita a barra de criação perde os títulos, não os botões: todos ficam visíveis e clicáveis, sem rolagem.
    @MainActor
    func testCreationBarKeepsButtonsWhenNarrow() throws {
        let app = launchNarrow(width: 600)
        let apps = app.buttons["create-apps-button"].firstMatch
        XCTAssertTrue(apps.waitForExistence(timeout: 10), "o botão Apps… existe")
        XCTAssertTrue(apps.isHittable, "o botão Apps… está visível a 600 pt")
        XCTAssertTrue(app.buttons["photos-import-button"].firstMatch.isHittable, "o botão Fotos está visível a 600 pt")
        XCTAssertTrue(app.buttons["create-links-button"].firstMatch.isHittable, "o botão Links está visível a 600 pt")
        // Sem título, o nome acessível continua sendo o do botão.
        for name in ["Nota", "Lembretes…", "Calendário…", "Arquivos…"] {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(button.exists && button.isHittable, "o botão \(name) está visível a 600 pt")
        }
        attachWindow(of: app, named: "barra-600")
    }

    /// Arquivo de tipo que o Buvard não abre vira cartão de referência; apagado, o cartão avisa e oferece apagar.
    @MainActor
    func testUnsupportedFileBecomesReferenceCard() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let name = "referencia-\(UUID().uuidString.prefix(8)).zip"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try Data(repeating: 7, count: 2_048).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "⌘V com um .zip deveria criar um cartão de referência")
        XCTAssertTrue(String(describing: card.value ?? "").contains("KB"), "o valor traz o tamanho: \(String(describing: card.value))")
        attachWindow(of: app, named: "referencia-encontrada")

        try FileManager.default.removeItem(at: url)
        // A conferência roda quando o app volta a ficar ativo: sai para o Finder e volta.
        XCUIApplication(bundleIdentifier: "com.apple.finder").activate()
        app.activate()
        let delete = app.buttons["card-missing-delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 10), "sem o arquivo, o cartão oferece apagar")
        XCTAssertTrue(String(describing: card.value ?? "").contains("não encontrado"), "o valor avisa: \(String(describing: card.value))")
        XCTAssertNotEqual(delete.label, name, "o botão de apagar tem o próprio rótulo, não o do cartão")
        XCTAssertTrue(delete.label.hasPrefix("Apagar cartão"), "rótulo do botão: \(delete.label)")
        attachWindow(of: app, named: "referencia-nao-encontrada")

        // Lixeira, confirmação, e o cartão some.
        delete.click()
        let confirm = app.sheets.firstMatch.buttons["Apagar"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "a lixeira pede confirmação")
        confirm.click()
        XCTAssertTrue(card.waitForNonExistence(timeout: 10), "confirmado, o cartão some")
    }

    /// Defeito relatado: um clique perto da borda do botão Voltar (fora do desenho da seta)
    /// acendia o vidro, mas não voltava. O clique simulado no centro nunca mostrava o problema.
    @MainActor
    func testBackRespondsToClickNearItsEdge() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)

        let back = app.buttons["Voltar"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.8)).click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "um clique em qualquer ponto do botão deve voltar")
    }

    /// O ponteiro para sobre o botão, como quem hesita, e o clique vale em qualquer ponto dele, com a barra lateral aberta ou fechada.
    @MainActor
    func testBackRespondsAcrossItsWholeArea() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        let points: [(name: String, x: CGFloat, y: CGFloat)] = [
            ("topo", 0.5, 0.12), ("centro", 0.5, 0.5), ("esquerda", 0.12, 0.5), ("direita", 0.88, 0.5), ("base", 0.5, 0.88),
        ]
        var failures: [String] = []
        for isSidebarOpen in [false, true] {
            if isSidebarOpen { app.buttons["murals-sidebar-button"].firstMatch.click() }
            for point in points {
                clickAfterHover(folder)
                let back = app.buttons["Voltar"].firstMatch
                XCTAssertTrue(back.waitForExistence(timeout: 5))
                Thread.sleep(forTimeInterval: 0.5)
                let target = back.coordinate(withNormalizedOffset: CGVector(dx: point.x, dy: point.y))
                target.hover()
                Thread.sleep(forTimeInterval: 1.2)
                target.click()
                if !back.waitForNonExistence(timeout: 1.5) {
                    failures.append("\(point.name), barra lateral \(isSidebarOpen ? "aberta" : "fechada"), botão \(back.frame)")
                    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                    shot.name = "voltar-sem-resposta-\(point.name)"
                    shot.lifetime = .keepAlways
                    add(shot)
                    app.typeKey(.escape, modifierFlags: [])
                    XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Esc deveria sair da pasta")
                }
                Thread.sleep(forTimeInterval: 0.4)
            }
        }
        XCTAssertEqual(failures, [], "o clique deveria valer em todo o botão")
    }

    /// Aproximar pelo teclado mantém parado o centro do que se vê: um cartão se afasta do
    /// centro exatamente na proporção do zoom (1,25×), em vez de o mural "fugir" para o canto.
    /// O centro é o do quadro do `board-canvas`, que é a área útil (abaixo da barra da janela e à direita da lista), e não o da
    /// janela: o mural passa por baixo da barra, e o centro da janela fica 26 pt acima do que se vê.
    @MainActor
    func testZoomInKeepsVisibleCenterInPlace() throws {
        let app = launch()
        let card = app.buttons["Running list of stuff"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let canvas = app.scrollViews["board-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let visible = canvas.frame
        let center = CGPoint(x: visible.midX, y: visible.midY)
        let before = CGPoint(x: card.frame.midX, y: card.frame.midY)

        app.typeKey("=", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 1.0)

        let after = CGPoint(x: card.frame.midX, y: card.frame.midY)
        let expected = CGPoint(x: center.x + (before.x - center.x) * 1.25, y: center.y + (before.y - center.y) * 1.25)
        XCTAssertEqual(after.x, expected.x, accuracy: 6)
        XCTAssertEqual(after.y, expected.y, accuracy: 6)
    }

    /// O botão de compartilhar da barra abre o menu com as quatro opções (não conclui nenhuma).
    @MainActor
    func testExportMenuListsTheOptions() throws {
        let app = launch()
        let button = app.descendants(matching: .any)["toolbar-share"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "o botão de compartilhar fica na barra")
        button.click()

        for title in ["Exportar como Imagem…", "Salvar uma Cópia…", "Enviar Imagem…", "Enviar Cópia…"] {
            XCTAssertTrue(app.menuItems[title].firstMatch.waitForExistence(timeout: 5), "falta \(title) no menu")
        }
        // Fecha o menu sem escolher nada.
        app.typeKey(.escape, modifierFlags: [])
    }

    /// O botão de informações abre o popover com o total de itens e as contagens por tipo.
    @MainActor
    func testInfoPopoverShowsCounts() throws {
        let app = launch()
        let button = app.buttons["toolbar-info"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "o botão de informações fica na barra")
        button.click()

        let popover = app.descendants(matching: .any)["board-info-popover"].firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5), "o popover de informações deveria abrir")
        let total = app.staticTexts["board-info-total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        let text = total.value as? String ?? ""
        XCTAssertNotNil(text.wholeMatch(of: /\d+ itens?( em \d+ pastas?)?/), "total inesperado: \(text)")
        XCTAssertTrue(app.staticTexts["Tamanho"].firstMatch.exists)

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(popover.waitForNonExistence(timeout: 5), "Esc fecha o popover")
    }

    /// O botão de ajuda abre o tutorial; as setas passam pelas sete páginas, e Fechar o dispensa.
    @MainActor
    func testTutorialSheetPagesThrough() throws {
        // O botão de ajuda tem de estar à vista qualquer que seja a preferência gravada no Mac.
        let app = launch(preferences: ["-showsTutorialButton", "YES"])
        let help = app.buttons["toolbar-help"].firstMatch
        XCTAssertTrue(help.waitForExistence(timeout: 10), "o botão de ajuda fica na barra")
        help.click()

        let sheet = app.descendants(matching: .any)["tutorial-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "a folha do tutorial deveria abrir")
        let next = app.buttons["tutorial-next"].firstMatch
        let previous = app.buttons["tutorial-previous"].firstMatch
        XCTAssertFalse(previous.isEnabled, "na primeira página não há para onde voltar")
        // Com o foco do teclado no link, o macOS 27 pinta um retângulo azul-claro em volta dele: o foco tem de sair de lá
        // assim que a folha assenta (sem navegação por teclado no sistema, ele nunca chega a entrar).
        let hide = app.descendants(matching: .any)["tutorial-hide-button"].firstMatch
        let focusLeft = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !Self.isKeyboardFocused(hide.debugDescription) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [focusLeft], timeout: 3), .completed, "o foco do teclado não fica no link de ocultar")
        attachWindow(of: app, named: "tutorial-primeira-pagina")
        for _ in 0..<6 {
            XCTAssertTrue(next.isEnabled)
            next.click()
        }
        XCTAssertFalse(next.isEnabled, "a sétima página é a última")
        XCTAssertTrue(previous.isEnabled)
        // Na última página o botão de avançar desabilita com o foco nele: o foco não pode voltar sozinho para o link.
        XCTAssertFalse(Self.isKeyboardFocused(hide.debugDescription), "na última página o foco não volta ao link de ocultar")
        attachWindow(of: app, named: "tutorial-ultima-pagina")

        app.buttons["tutorial-close"].firstMatch.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Fechar dispensa a folha")
    }

    /// O foco do teclado não é propriedade pública do elemento no macOS: só aparece na linha "Attributes:" da descrição de
    /// depuração dele (as linhas seguintes citam os ancestrais, que também podem estar marcados).
    nonisolated private static func isKeyboardFocused(_ debugDescription: String) -> Bool {
        debugDescription.split(separator: "\n").first { $0.hasPrefix("Attributes:") }?.contains("Keyboard Focused") ?? false
    }

    /// Escolhe um comando da barra de menus, achando o menu pelo comando (que vale em qualquer idioma do sistema). A barra fica
    /// oculta até o ponteiro chegar ao topo da tela.
    @MainActor
    private func chooseMenuCommand(_ title: String, in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: title).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o comando \(title) deveria estar em um menu da barra")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        app.menuItems[title].firstMatch.click()
    }

    /// Devolve ao estado de antes uma preferência trocada pelo menu Visualizar, sem afirmar nada: clica no comando só se o menu o
    /// oferece (com "Mostrar Minimapa" à mostra, a preferência ficou desligada). Idempotente, então serve de `addTeardownBlock`,
    /// que roda em qualquer desfecho do teste.
    @MainActor
    private static func restoreMenuCommand(_ title: String, in app: XCUIApplication) {
        guard app.state != .notRunning else { return }
        app.activate()
        let menuBar = app.menuBars.firstMatch
        guard menuBar.waitForExistence(timeout: 5) else { return }
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: title).firstMatch
        guard menu.waitForExistence(timeout: 2) else { return }
        menu.click()
        app.menuItems[title].firstMatch.click()
    }

    /// Abre Visualizar e põe o ponteiro em "Destacar", que abre o submenu; devolve o menu Visualizar aberto.
    @MainActor
    private func openHighlightSubmenu(in app: XCUIApplication) -> XCUIElement {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: "Destacar").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o menu Visualizar deveria oferecer Destacar")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        let highlight = menu.menuItems["Destacar"].firstMatch
        XCTAssertTrue(highlight.waitForExistence(timeout: 5), "Visualizar tem o submenu Destacar")
        highlight.hover()
        return menu
    }

    /// Abre os Ajustes (⌘,) na aba pedida e devolve o elemento com o identificador dado.
    @MainActor
    private static func openSettings(tab: String, element identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.typeKey(",", modifierFlags: .command)
        let tabButton = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", tab, tab))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(tabButton.waitForExistence(timeout: 10), "a aba \(tab) dos Ajustes deveria existir")
        tabButton.click()
        // Um interruptor de formulário aparece como "switch" ou como caixa de seleção, conforme o estilo; o que tem valor é um deles.
        let element = app.descendants(matching: .any).matching(identifier: identifier)
            .matching(
                NSPredicate(
                    format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.checkBox.rawValue,
                    XCUIElement.ElementType.switch.rawValue)
            )
            .firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "falta \(identifier) na aba \(tab)")
        return element
    }

    /// Rola o formulário da janela de Ajustes até o controle ficar à vista (a aba Geral é mais alta que a janela).
    @MainActor
    private static func scrollSettingsToShow(_ element: XCUIElement, in app: XCUIApplication) {
        let form = app.windows.containing(.any, identifier: element.identifier).firstMatch.scrollViews.firstMatch
        for _ in 0..<12 where !element.isHittable {
            form.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "\(element.identifier) deveria ficar à vista depois de rolar: \(element.frame)")
    }

    /// O ajuste do ícone da barra de menus alterna e volta. O ícone em si (`NSStatusItem`) não aparece na árvore de acessibilidade
    /// do app, então a evidência é o valor do controle; a regra que esconde o ícone é coberta no teste de unidade do coordenador.
    @MainActor
    func testMenuBarIconSettingToggles() throws {
        let app = launch()
        let toggle = Self.openSettings(tab: "Painel", element: "settings-menu-bar-icon", in: app)
        let initial = String(describing: toggle.value)
        toggle.click()
        XCTAssertNotEqual(String(describing: toggle.value), initial, "clicar deveria alternar o ajuste")
        toggle.click()
        XCTAssertEqual(String(describing: toggle.value), initial, "clicar de novo volta ao valor inicial")
        app.typeKey("w", modifierFlags: .command)
    }

    /// Desligar "Mostrar o botão de ajuda na barra" some com o `toolbar-help`; ligar de novo o traz de volta. O item continua
    /// declarado na barra (só escondido), e a escolha sobrevive a fechar e reabrir o app.
    @MainActor
    func testTutorialButtonToggleHidesAndShowsToolbarHelp() throws {
        let app = launch()
        let help = app.buttons["toolbar-help"].firstMatch
        XCTAssertTrue(
            app.descendants(matching: .any)["toolbar-share"].firstMatch.waitForExistence(timeout: 10), "a barra deveria estar à vista")
        // A preferência é a real do app e pode estar desligada: o teste parte do estado encontrado e o devolve em qualquer desfecho.
        let foundShown = help.exists
        addTeardownBlock { @MainActor in Self.restoreTutorialButton(shown: foundShown, in: app) }
        if !foundShown {
            Self.flipTutorialButton(in: app)
            XCTAssertTrue(help.waitForExistence(timeout: 5), "ligado pelos Ajustes, o botão de ajuda deveria aparecer")
        }
        let toggle = Self.openSettings(tab: "Geral", element: "settings-tutorial-button", in: app)
        // A aba Geral é alta: em tela pequena o interruptor fica abaixo da dobra do formulário. Rola a janela de Ajustes até ele
        // ficar à vista, como a pessoa faria.
        Self.scrollSettingsToShow(toggle, in: app)
        toggle.click()
        XCTAssertTrue(help.waitForNonExistence(timeout: 5), "o botão de ajuda deveria sumir da barra")
        app.typeKey("w", modifierFlags: .command)

        // Reabre o app sem apagar nada: a barra continua sem o botão.
        let reopened = launch("-uiTestingKeep")
        addTeardownBlock { @MainActor in Self.restoreTutorialButton(shown: foundShown, in: reopened) }
        XCTAssertTrue(
            reopened.descendants(matching: .any)["toolbar-share"].firstMatch.waitForExistence(timeout: 10), "a barra deveria estar à vista")
        XCTAssertFalse(reopened.buttons["toolbar-help"].firstMatch.exists, "o botão de ajuda continua escondido depois de reabrir")

        let reopenedToggle = Self.openSettings(tab: "Geral", element: "settings-tutorial-button", in: reopened)
        Self.scrollSettingsToShow(reopenedToggle, in: reopened)
        reopenedToggle.click()
        reopened.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(reopened.buttons["toolbar-help"].firstMatch.waitForExistence(timeout: 10), "o botão de ajuda deveria voltar")
    }

    /// Alterna "Mostrar o botão de ajuda na barra" pelos Ajustes e fecha a janela deles.
    @MainActor
    private static func flipTutorialButton(in app: XCUIApplication) {
        let toggle = openSettings(tab: "Geral", element: "settings-tutorial-button", in: app)
        scrollSettingsToShow(toggle, in: app)
        toggle.click()
        app.typeKey("w", modifierFlags: .command)
    }

    /// Devolve o botão de ajuda da barra ao estado de antes do teste (`shown`), sem afirmar nada: só alterna se o estado atual
    /// difere. Idempotente, então serve de `addTeardownBlock`, que roda em qualquer desfecho do teste.
    @MainActor
    private static func restoreTutorialButton(shown: Bool, in app: XCUIApplication) {
        guard app.state != .notRunning,
            app.descendants(matching: .any)["toolbar-share"].firstMatch.waitForExistence(timeout: 5),
            app.buttons["toolbar-help"].firstMatch.exists != shown
        else { return }
        app.activate()
        flipTutorialButton(in: app)
    }

    /// O menu Visualizar tem exatamente um "Personalizar Barra de Ferramentas…" (o do app e o do sistema não se duplicam), e ele
    /// abre a paleta de personalização da barra.
    @MainActor
    func testViewMenuHasOneCustomizeToolbarItem() throws {
        let app = launch()
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5))
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let isCustomize = NSPredicate(format: "title BEGINSWITH 'Personalizar Barra' OR title BEGINSWITH 'Customize Toolbar'")
        let view = app.menuBars.menuBarItems.containing(.menuItem, identifier: "Mostrar Todos os Murais").firstMatch
        XCTAssertTrue(view.waitForExistence(timeout: 5), "o menu Visualizar deveria existir")
        view.click()
        let items = view.menus.menuItems.matching(isCustomize)
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5), "deveria haver um item de personalizar a barra")
        XCTAssertEqual(items.count, 1, "o menu Visualizar deveria ter exatamente um item de personalizar a barra")
        XCTAssertTrue(items.firstMatch.isEnabled, "com a janela principal em foco o item vale")
        items.firstMatch.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5), "a paleta de personalização deveria abrir")
        // O único botão da paleta fecha (Concluído, ou Done, conforme o idioma do sistema).
        let done = app.sheets.firstMatch.buttons.firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "a paleta deveria ter o botão de concluir")
        done.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForNonExistence(timeout: 5), "a paleta deveria fechar")
    }

    /// Com a preferência do botão de ajuda desligada, a barra não mostra o `toolbar-help` (e o menu Ajuda continua com o tutorial).
    @MainActor
    func testHiddenTutorialButtonPreferenceRemovesTheToolbarHelp() throws {
        let app = launch(preferences: ["-showsTutorialButton", "NO"])
        XCTAssertTrue(
            app.descendants(matching: .any)["toolbar-share"].firstMatch.waitForExistence(timeout: 10), "a barra deveria estar à vista")
        XCTAssertFalse(app.buttons["toolbar-help"].firstMatch.exists, "o botão de ajuda deveria estar escondido")
    }

    /// Ajuda › Ajuda do Buvard abre a mesma folha do botão.
    @MainActor
    func testHelpMenuOpensTheTutorial() throws {
        let app = launch()
        chooseMenuCommand("Ajuda do Buvard", in: app)
        let sheet = app.descendants(matching: .any)["tutorial-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "a folha do tutorial deveria abrir")
        app.buttons["tutorial-close"].firstMatch.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    /// Arquivo › Exportar como Imagem… desenha o mural e abre o painel de salvar; Esc o cancela.
    @MainActor
    func testFileMenuExportImageOpensTheSavePanel() throws {
        let app = launch()
        chooseMenuCommand("Exportar como Imagem…", in: app)
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 30), "o painel de salvar a imagem deveria abrir")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "Esc cancela o painel")
    }

    /// O menu de zoom da barra muda o zoom, o rótulo acompanha a porcentagem, e ⌘0 volta a 100%.
    @MainActor
    func testZoomMenuChangesTheZoomValue() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Running list of stuff"].firstMatch.waitForExistence(timeout: 10))
        let menu = app.menuButtons["toolbar-zoom"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o menu de zoom deveria estar na barra")
        func zoomText() -> String { menu.value as? String ?? "" }
        XCTAssertEqual(zoomText(), "100%")

        menu.click()
        let preset = app.menuItems["zoom-150"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5), "o menu deveria listar 150 %")
        preset.click()
        let changed = NSPredicate { _, _ in zoomText() == "150%" }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 5), .completed,
            "o rótulo do menu deveria mostrar 150%")

        app.typeKey("0", modifierFlags: .command)
        let reset = NSPredicate { _, _ in zoomText() == "100%" }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reset, object: nil)], timeout: 5), .completed,
            "⌘0 deveria voltar o zoom a 100%")
    }

    /// Ampliado além da janela, o mural mostra o minimapa no canto; um clique nele leva a janela até aquele ponto, e o menu
    /// Visualizar o esconde e o mostra de novo.
    @MainActor
    func testMinimapAppearsWhenBoardExceedsWindowAndNavigates() throws {
        let app = launch()
        // A preferência real pode estar desligada no Mac de quem roda: liga pelo menu e devolve o que encontrou ao fim.
        if app.menuBars.menuBarItems.containing(.menuItem, identifier: "Mostrar Minimapa").firstMatch.waitForExistence(timeout: 3) {
            addTeardownBlock { @MainActor in Self.restoreMenuCommand("Ocultar Minimapa", in: app) }
            Self.restoreMenuCommand("Mostrar Minimapa", in: app)
        }
        let cottage = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(cottage.waitForExistence(timeout: 10))
        let menu = app.menuButtons["toolbar-zoom"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o menu de zoom deveria estar na barra")
        menu.click()
        let preset = app.menuItems["zoom-200"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5), "o menu deveria listar 200 %")
        preset.click()

        let minimap = app.descendants(matching: .any)["minimap"].firstMatch
        XCTAssertTrue(minimap.waitForExistence(timeout: 5), "ampliado, o mural passa da janela e o minimapa aparece")
        XCTAssertTrue(minimap.label.hasPrefix("Minimapa, mostrando"), "o estado vai no rótulo: \(minimap.label)")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "Minimapa"
        shot.lifetime = .keepAlways
        add(shot)

        // Um clique perto do canto de cima à esquerda do minimapa leva a janela para lá, e os cartões andam na tela.
        let before = cottage.frame
        minimap.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).click()
        let moved = NSPredicate { _, _ in
            let after = cottage.frame
            return abs(after.minX - before.minX) > 40 || abs(after.minY - before.minY) > 40
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5), .completed,
            "o clique no minimapa deveria levar a janela até o ponto: \(before) → \(cottage.frame)")

        // `showsMinimap` é a preferência real do app: volta a ligada em qualquer desfecho.
        addTeardownBlock { @MainActor in Self.restoreMenuCommand("Mostrar Minimapa", in: app) }
        chooseMenuCommand("Ocultar Minimapa", in: app)
        XCTAssertTrue(minimap.waitForNonExistence(timeout: 5), "Visualizar › Ocultar Minimapa o esconde")
        chooseMenuCommand("Mostrar Minimapa", in: app)
        XCTAssertTrue(minimap.waitForExistence(timeout: 5), "e Mostrar Minimapa o traz de volta")
    }

    /// O clique direito no minimapa oferece "Ocultar Minimapa", que grava a mesma preferência do menu Visualizar.
    @MainActor
    func testMinimapContextMenuHidesIt() throws {
        let app = launch()
        // A preferência real pode estar desligada no Mac de quem roda: liga pelo menu e devolve o que encontrou ao fim.
        if app.menuBars.menuBarItems.containing(.menuItem, identifier: "Mostrar Minimapa").firstMatch.waitForExistence(timeout: 3) {
            addTeardownBlock { @MainActor in Self.restoreMenuCommand("Ocultar Minimapa", in: app) }
            Self.restoreMenuCommand("Mostrar Minimapa", in: app)
        }
        let menu = app.menuButtons["toolbar-zoom"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "o menu de zoom deveria estar na barra")
        menu.click()
        let preset = app.menuItems["zoom-200"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5), "o menu deveria listar 200 %")
        preset.click()

        let minimap = app.descendants(matching: .any)["minimap"].firstMatch
        XCTAssertTrue(minimap.waitForExistence(timeout: 5), "ampliado, o mural passa da janela e o minimapa aparece")

        // Os testes usam a preferência real do app: ela volta ao que era em qualquer desfecho, inclusive numa falha daqui para baixo.
        addTeardownBlock { @MainActor in Self.restoreMenuCommand("Mostrar Minimapa", in: app) }

        minimap.rightClick()
        // O item de Visualizar tem o mesmo nome e vem antes na árvore, mas fechado fica sem quadro: só o do menu aberto é clicável.
        openMenuColor("Ocultar Minimapa", in: app).click()
        XCTAssertTrue(minimap.waitForNonExistence(timeout: 5), "o clique direito › Ocultar Minimapa deveria esconder o minimapa")

        // Visualizar passar a oferecer "Mostrar Minimapa" prova que o clique direito gravou a mesma chave do menu.
        chooseMenuCommand("Mostrar Minimapa", in: app)
        XCTAssertTrue(minimap.waitForExistence(timeout: 5), "e Mostrar Minimapa o traz de volta")
    }

    /// Visualizar › Destacar › Notas liga o filtro da barra flutuante (botão selecionado, item do menu marcado ao reabrir), e
    /// Visualizar › Ocultar Filtros faz o grupo sumir e limpa o destaque.
    @MainActor
    func testViewMenuHighlightsAndHidesFilters() throws {
        let app = launch()
        let notes = app.buttons["Notas"].firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 10), "a barra flutuante tem o botão Notas")
        XCTAssertFalse(notes.isSelected, "o mural começa sem destaque")
        // A preferência real do app (`showsBoardFilters`) volta a ligada em qualquer desfecho.
        addTeardownBlock { @MainActor in Self.restoreMenuCommand("Mostrar Filtros", in: app) }

        let view = openHighlightSubmenu(in: app)
        let notesItem = view.menuItems["Destacar"].menuItems["Notas"].firstMatch
        XCTAssertTrue(notesItem.waitForExistence(timeout: 5), "Destacar lista Notas")
        notesItem.click()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in notes.isSelected }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, "Destacar › Notas deveria selecionar o botão Notas")

        // A marca "✓" do item não chega ao XCUITest no macOS (nem como valor, nem como seleção): quem prova o destaque é o botão
        // da barra, acima. Aqui só se confere que o submenu continua alcançável com o destaque ligado.
        let reopened = openHighlightSubmenu(in: app)
        XCTAssertTrue(
            reopened.menuItems["Destacar"].menuItems["Notas"].firstMatch.waitForExistence(timeout: 5),
            "Destacar lista Notas ao reabrir")

        // Ocultar Filtros no mesmo menu aberto: o grupo some da barra.
        reopened.menuItems["Ocultar Filtros"].firstMatch.click()
        XCTAssertTrue(notes.waitForNonExistence(timeout: 5), "Ocultar Filtros deveria tirar o grupo de filtros da barra")

        // Mostrar de novo prova que a preferência foi gravada e que o destaque foi limpo ao ocultar.
        chooseMenuCommand("Mostrar Filtros", in: app)
        XCTAssertTrue(notes.waitForExistence(timeout: 5), "Mostrar Filtros traz o grupo de volta")
        XCTAssertFalse(notes.isSelected, "Ocultar Filtros deveria ter limpado o destaque")
    }

    /// Arrastar um cartão solto o move sem abri-lo, e a nova posição sobrevive a fechar e reabrir o app.
    @MainActor
    func testDraggingCardMovesItAndKeepsPosition() throws {
        let app = launch()
        let card = app.buttons["Things I need"].firstMatch
        let parked = app.buttons["Today"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let before = card.frame

        drag(card, dx: 40, dy: 200)

        XCTAssertFalse(app.buttons["Voltar"].waitForExistence(timeout: 1), "arrastar não deve abrir o cartão")
        let moved = card.frame
        XCTAssertEqual(moved.minX - before.minX, 40, accuracy: 4)
        XCTAssertEqual(moved.minY - before.minY, 200, accuracy: 4)

        // O mural reabre centralizado na janela de agora: compara com um cartão que ficou parado.
        let relative = CGPoint(x: moved.minX - parked.frame.minX, y: moved.minY - parked.frame.minY)

        app.terminate()
        let reopened = launch("-uiTestingKeep")
        let again = reopened.buttons["Things I need"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10), "o cartão deveria continuar após reabrir")
        let reopenedParked = reopened.buttons["Today"].firstMatch.frame
        XCTAssertEqual(again.frame.minX - reopenedParked.minX, relative.x, accuracy: 4)
        XCTAssertEqual(again.frame.minY - reopenedParked.minY, relative.y, accuracy: 4)
    }

    /// Arrastar a pasta com a prévia aberta leva a prévia junto e não abre a pasta.
    @MainActor
    func testDraggingFolderMovesItsPreviewToo() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.hover()
        let peekCard = app.buttons["Meeting Notes – Andrea and Jasmine"].firstMatch
        XCTAssertTrue(peekCard.waitForExistence(timeout: 5), "a prévia deveria abrir com o ponteiro sobre a pasta")
        // Espera a entrada da prévia terminar, para medir os quadros finais.
        Thread.sleep(forTimeInterval: 0.6)
        let folderBefore = folder.frame
        let peekBefore = peekCard.frame

        // Para cima, onde não há cartão: 160 pt para a direita soltavam a pasta sobre "44th Street", que a guardava dentro dela.
        drag(folder, dx: 0, dy: -90)

        XCTAssertFalse(app.buttons["Voltar"].waitForExistence(timeout: 1), "arrastar não deve abrir a pasta")
        XCTAssertTrue(peekCard.exists, "a prévia deveria continuar aberta")
        XCTAssertEqual(folder.frame.minY - folderBefore.minY, -90, accuracy: 4)
        XCTAssertEqual(peekCard.frame.minY - peekBefore.minY, -90, accuracy: 4)
    }

    /// A prévia abre do lado que cabe: com espaço, à direita da pasta; com a pasta encostada na borda direita da janela, à
    /// esquerda dela, sem cobrir a pasta.
    @MainActor
    func testFolderPeekFlipsLeftNearRightEdge() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        let peek = app.descendants(matching: .any).matching(identifier: "folder-peek").firstMatch

        // O quadro da pasta é lido antes de abrir a prévia: com ela aberta há dois botões "The Cottage" (a pasta e o cartão
        // filho de mesmo nome) e o `folder` apontaria para qualquer um dos dois.
        let startFrame = folder.frame
        // A grade de 3 colunas de "The Cottage" (6 células: 5 cartões de 96 pt e os dois post-its dividindo uma) tem 308 pt, e o
        // vão à direita da pasta (leque de 43 pt + 14 pt) tem 57 pt: sem essa largura livre à direita da pasta, a prévia já
        // nasceria à esquerda e o começo do teste não valeria.
        try XCTSkipUnless(
            window.frame.maxX - startFrame.maxX >= 57 + 308 + 12,
            "janela estreita demais: faltam \(Int(57 + 308 + 12 - (window.frame.maxX - startFrame.maxX))) pt à direita da pasta para a prévia abrir desse lado"
        )

        folder.hover()
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "a prévia deveria abrir com o ponteiro sobre a pasta")
        let openPeek = settledFrame(of: peek)
        XCTAssertGreaterThanOrEqual(openPeek.minX, startFrame.maxX, "com espaço, a prévia abre à direita: \(openPeek)")

        // Leva a pasta para perto da borda direita da janela (o cartão tem 120 pt): à direita a prévia não cabe mais.
        drag(folder, dx: window.frame.maxX - 150 - startFrame.minX, dy: 0)
        app.buttons["Today"].firstMatch.hover()
        XCTAssertTrue(peek.waitForNonExistence(timeout: 5), "a prévia fecha com o ponteiro fora da pasta")
        // De novo sem prévia aberta: só há um botão "The Cottage".
        let folderFrame = folder.frame

        folder.hover()
        XCTAssertTrue(peek.waitForExistence(timeout: 5))
        let peekFrame = settledFrame(of: peek)
        attachScreenshot(of: app, named: "Prévia à esquerda da pasta perto da borda direita")
        // Com os cartões maiores a prévia mede cerca de 600 pt e a esquerda da pasta é cheia de cartões: o layout (`FolderPeekLayout`)
        // pode preferir embaixo ou em cima, sem cobrir ninguém. O que vale é não ir para a direita, não cobrir a pasta e caber.
        XCTAssertFalse(peekFrame.intersects(folderFrame), "a prévia não cobre a pasta: pasta \(folderFrame), prévia \(peekFrame)")
        XCTAssertLessThanOrEqual(peekFrame.minX, folderFrame.minX, "a prévia não vai para a direita: \(folderFrame), \(peekFrame)")
        XCTAssertGreaterThanOrEqual(peekFrame.minX, window.frame.minX, "e cabe na janela: \(peekFrame)")
        XCTAssertLessThanOrEqual(peekFrame.maxX, window.frame.maxX, "e cabe na janela: \(peekFrame)")
    }

    /// Sete fotos numa pasta aparecem na prévia em grade de células iguais (3 × 3), e não numa fileira de sete que sairia da janela.
    @MainActor
    func testFolderPeekShowsManyPhotosAsGrid() throws {
        let app = launch()
        let photos = try (0..<7).map { try Self.makePNG(named: "grade-\($0 + 1)", width: 30, height: 40) }
        paste(photos, intoFolder: "44th Street", in: app)

        let folder = app.buttons["44th Street"].firstMatch
        let peek = app.descendants(matching: .any).matching(identifier: "folder-peek").firstMatch
        folder.hover()
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "a prévia deveria abrir com o ponteiro sobre a pasta")
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(of: app, named: "Prévia em grade com sete fotos")
        let frame = peek.frame
        let photo = app.buttons["grade-1"].firstMatch.frame
        // Uma fileira de sete teria mais de sete fotos de largura; a grade tem três colunas e três linhas.
        XCTAssertLessThan(frame.width, photo.width * 4, "a grade tem três colunas: \(frame), foto \(photo)")
        XCTAssertGreaterThan(frame.height, photo.height * 2.5, "e três linhas: \(frame), foto \(photo)")
        XCTAssertTrue(app.buttons["grade-7"].firstMatch.exists, "a foto mais nova aparece na prévia")
    }

    /// Abre a pasta, cola cada arquivo dentro dela (esperando o cartão aparecer) e volta ao mural.
    @MainActor
    private func paste(_ files: [URL], intoFolder folderName: String, in app: XCUIApplication) {
        let folder = app.buttons[folderName].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)
        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        for url in files {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            app.typeKey("v", modifierFlags: .command)
            let name = url.deletingPathExtension().lastPathComponent
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 10), "⌘V deveria criar o cartão \(name) na pasta")
        }
        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        // O ponteiro fica onde estava o Voltar: começa embaixo, no vazio, como em `launch()`.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
    }

    /// Com zoom, o cartão acompanha o ponteiro: o arrasto é medido em pontos do mural, sem o zoom.
    @MainActor
    func testDraggingWithZoomKeepsCardUnderPointer() throws {
        let app = launch()
        let card = app.buttons["Running list of stuff"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        app.typeKey("=", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 1.0)
        let before = card.frame

        drag(card, dx: 0, dy: 150)

        XCTAssertFalse(app.buttons["Voltar"].waitForExistence(timeout: 1), "arrastar não deve abrir o cartão")
        let after = card.frame
        XCTAssertEqual(after.minX - before.minX, 0, accuracy: 5)
        XCTAssertEqual(after.minY - before.minY, 150, accuracy: 5)
    }

    /// Soltar um cartão sobre uma pasta o guarda nela: some do mural, aparece dentro e continua lá após reabrir.
    @MainActor
    func testDroppingCardOnFolderStoresIt() throws {
        let app = launch()
        let card = app.buttons["Today"].firstMatch
        let folder = app.buttons["44th Street"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // A pasta aceita o cartão assim que o ponteiro chega nela.
        start.click(
            forDuration: 0.3, thenDragTo: folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            withVelocity: .default, thenHoldForDuration: Self.folderHold)

        // Afasta o ponteiro das pastas, para nenhuma prévia mostrar o cartão guardado.
        app.buttons["Alpha"].firstMatch.hover()
        XCTAssertTrue(app.buttons["Today"].waitForNonExistence(timeout: 3), "o cartão guardado sai do mural")

        clickAfterHover(folder)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5), "o cartão aparece dentro da pasta")

        app.terminate()
        let reopened = launch("-uiTestingKeep")
        let restoredBack = reopened.buttons["Voltar"].firstMatch
        XCTAssertTrue(restoredBack.waitForExistence(timeout: 10), "a pasta aberta deveria ser restaurada")
        XCTAssertTrue(reopened.buttons["Today"].waitForExistence(timeout: 5), "o cartão continua dentro da pasta após reabrir")

        restoredBack.click()
        XCTAssertTrue(restoredBack.waitForNonExistence(timeout: 5))
        let alpha = reopened.buttons["Alpha"].firstMatch
        XCTAssertTrue(alpha.waitForExistence(timeout: 10))
        alpha.hover()
        XCTAssertTrue(reopened.buttons["Today"].waitForNonExistence(timeout: 3), "o cartão não volta ao mural")
    }

    /// Soltar na hora, sem parar sobre a pasta, já guarda o cartão: a pasta não espera nada.
    @MainActor
    func testQuickDropOnFolderStoresCard() throws {
        let app = launch()
        let card = app.buttons["Today"].firstMatch
        let folder = app.buttons["44th Street"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(folder.waitForExistence(timeout: 10))

        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(forDuration: 0.3, thenDragTo: folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))

        // Afasta o ponteiro das pastas, para nenhuma prévia mostrar o cartão guardado.
        app.buttons["Alpha"].firstMatch.hover()
        XCTAssertTrue(app.buttons["Today"].waitForNonExistence(timeout: 3), "soltar na hora sobre a pasta guarda o cartão")
        XCTAssertFalse(app.buttons["Voltar"].exists, "a pasta não abriu")
    }

    @MainActor
    func testDroppingSelectionOnFolderStoresBothCards() throws {
        let app = launch()
        let first = app.buttons["Today"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        let folder = app.buttons["44th Street"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCUIElement.perform(withKeyModifiers: .command) {
            first.click()
            second.click()
        }
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(
                forDuration: 0.3, thenDragTo: folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .default, thenHoldForDuration: Self.folderHold)
        clickAfterHover(folder)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Alpha"].waitForExistence(timeout: 5))
        app.terminate()
        let reopened = launch("-uiTestingKeep")
        XCTAssertTrue(reopened.buttons["Today"].waitForExistence(timeout: 10))
        XCTAssertTrue(reopened.buttons["Alpha"].waitForExistence(timeout: 5))
    }

    /// O cartão de foto nasce na proporção do arquivo (40 × 30, 4:3) com o lado maior em 240, ou seja, 240 × 180: o quadro dele
    /// não tem sobra. O arrasto do canto aumenta o cartão sem tirá-lo do lugar, livre entre as proporções da lista (300 × 240
    /// é 1,25, a 6,5 % de 4:3, fora da faixa de encaixe de 5 %), e o tamanho volta igual ao reabrir o mural.
    @MainActor
    func testImageResizeGrowsFromCornerAndPersists() throws {
        let app = launch()
        let card = try pasteImage(named: "foto-redimensionar", in: app)
        let before = card.frame
        XCTAssertEqual(before.width, 240, accuracy: 2, "o teste supõe zoom 1: \(before)")
        XCTAssertEqual(before.width / before.height, 4.0 / 3.0, accuracy: 0.02, "proporção do arquivo: \(before)")
        attachScreenshot(of: app, named: "Foto antes do arrasto")
        dragCorner(of: card, by: CGVector(dx: 60, dy: 60))
        let after = settledFrame(of: card)
        attachScreenshot(of: app, named: "Foto depois do arrasto livre")
        XCTAssertEqual(after.minX, before.minX, accuracy: 2, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.minY, before.minY, accuracy: 2, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.width, before.width + 60, accuracy: 4, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.height, before.height + 60, accuracy: 4, "antes: \(before), depois: \(after)")
        // O salvamento automático espera 250 ms e grava em segundo plano; o `terminate()` do teste encerra à força, sem esperar.
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        let reopened = launch("-uiTestingKeep")
        let restored = reopened.buttons["foto-redimensionar"].firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        XCTAssertEqual(restored.frame.width, after.width, accuracy: 2)
        XCTAssertEqual(restored.frame.height, after.height, accuracy: 2)
    }

    /// Passando perto da proporção da foto (4:3), o canto encaixa nela; um segundo arrasto, a partir do tamanho novo, continua
    /// encaixando. Supõe o zoom 1 do rascunho de exemplo, conferido pela altura padrão de 180 (240 × 180).
    @MainActor
    func testImageResizeSnapsToPhotoProportionAndRepeats() throws {
        let app = launch()
        let card = try pasteImage(named: "foto-encaixe", in: app)
        let before = card.frame
        XCTAssertEqual(before.height, 180, accuracy: 2, "o teste supõe zoom 1: \(before)")
        // 240 × 180 + 40 × 28 dá 280 × 208, a 1% de 4:3: a largura anda mais (17 % contra 16 %) e encaixa em 280 × 210.
        dragCorner(of: card, by: CGVector(dx: 40, dy: 28))
        let snapped = settledFrame(of: card)
        attachScreenshot(of: app, named: "Foto encaixada em 4:3")
        XCTAssertEqual(snapped.width / snapped.height, 4.0 / 3.0, accuracy: 0.01, "encaixe: \(snapped)")
        XCTAssertEqual(snapped.width, before.width + 40, accuracy: 4, "encaixe: \(snapped)")
        XCTAssertEqual(snapped.minX, before.minX, accuracy: 2)
        XCTAssertEqual(snapped.minY, before.minY, accuracy: 2)
        // 280 × 210 + 40 × 28 dá 320 × 238, a 0,6% de 4:3: encaixa em 320 × 240.
        dragCorner(of: card, by: CGVector(dx: 40, dy: 28))
        let repeated = settledFrame(of: card)
        attachScreenshot(of: app, named: "Foto depois do segundo arrasto")
        XCTAssertEqual(repeated.width, snapped.width + 40, accuracy: 4, "segundo arrasto: \(repeated)")
        XCTAssertEqual(repeated.width / repeated.height, 4.0 / 3.0, accuracy: 0.01, "segundo arrasto: \(repeated)")
        XCTAssertEqual(repeated.minX, before.minX, accuracy: 2)
    }

    /// Com zoom, o encaixe é medido em pontos do mural: a foto em pé (30 × 40) encaixa na proporção dela, 3:4. A 1,25×, 37,5 × 62,5
    /// pontos de tela são +30 × +50 no mural: 180 × 240 + 30 × 50 dá 210 × 290, a 3,5 % de 3:4, e a altura, que anda mais, fica em
    /// 290 com a largura em 217,5.
    @MainActor
    func testImageResizeWithZoomSnapsPortraitPhoto() throws {
        let app = launch()
        let card = try pasteImage(named: "foto-em-pe", pixels: (30, 40), in: app)
        app.typeKey("=", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 1.0)
        let before = card.frame
        XCTAssertEqual(before.height, 240 * 1.25, accuracy: 3, "o teste supõe zoom 1,25: \(before)")
        XCTAssertEqual(before.width / before.height, 3.0 / 4.0, accuracy: 0.02, "proporção do arquivo: \(before)")
        dragCorner(of: card, by: CGVector(dx: 37.5, dy: 62.5))
        let after = settledFrame(of: card)
        attachScreenshot(of: app, named: "Foto em pé encaixada em 3:4 com zoom")
        XCTAssertEqual(after.width / after.height, 3.0 / 4.0, accuracy: 0.01, "encaixe: \(after)")
        XCTAssertEqual(after.height, before.height + 62.5, accuracy: 4, "encaixe: \(after)")
        XCTAssertEqual(after.minX, before.minX, accuracy: 2)
        XCTAssertEqual(after.minY, before.minY, accuracy: 2)
    }

    /// Cola uma foto no mural do exemplo, 40 × 30 se nada for dito, e devolve o cartão dela.
    @MainActor
    private func pasteImage(
        named name: String, pixels: (width: Int, height: Int) = (40, 30), in app: XCUIApplication
    ) throws -> XCUIElement {
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let window = app.windows.firstMatch
        let url = try Self.makePNG(named: name, width: pixels.width, height: pixels.height)
        // A foto colada nasce na vaga livre mais perto do meio da vista. Na janela de teste (1240 × 800) os cartões do exemplo
        // enchem a vista e a única vaga fica encostada na borda direita: o mural é esvaziado antes (⌘A, ⌫, Apagar).
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        let confirm = app.buttons["Apagar"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "apagar os cartões marcados pede confirmação")
        confirm.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForNonExistence(timeout: 5), "o mural fica vazio antes de colar")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons[name].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let frame = settledFrame(of: card)
        // Sem a limpeza acima, a foto nasceria encostada na borda direita e o canto que cresce sairia da janela. Sem folga, o
        // teste para aqui, com os quadros na mensagem.
        XCTAssertTrue(
            window.frame.insetBy(dx: 150, dy: 100).contains(frame), "a foto precisa de folga na janela: \(frame) em \(window.frame)")
        return card
    }

    /// Arrastar o canto de cima, à esquerda, de uma foto muda a origem e deixa o canto de baixo, à direita, onde estava.
    @MainActor
    func testImageResizeFromTopLeadingKeepsOppositeCorner() throws {
        let app = launch()
        let card = try pasteImage(named: "foto-canto-cima", in: app)
        let before = card.frame
        XCTAssertEqual(before.height, 180, accuracy: 2, "o teste supõe zoom 1: \(before)")
        attachScreenshot(of: app, named: "Foto antes do arrasto pelo canto de cima")
        // -60 × -60 dá 300 × 240 (1,25), fora da faixa de encaixe de 4:3; com -40 daria 280 × 220, que encaixaria.
        dragCorner(of: card, from: CGVector(dx: 0.03, dy: 0.03), by: CGVector(dx: -60, dy: -60))
        let after = settledFrame(of: card)
        attachScreenshot(of: app, named: "Foto depois do arrasto pelo canto de cima")
        XCTAssertEqual(after.minX, before.minX - 60, accuracy: 4, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.minY, before.minY - 60, accuracy: 4, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.maxX, before.maxX, accuracy: 2, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.maxY, before.maxY, accuracy: 2, "antes: \(before), depois: \(after)")
    }

    /// Um post-it redimensionado pelo canto de cima, à direita: a largura e a altura crescem, o canto de baixo, à esquerda, não anda.
    @MainActor
    func testStickyResizeFromTopTrailing() throws {
        let app = launch()
        let sticky = app.buttons["The idea is this"].firstMatch
        XCTAssertTrue(sticky.waitForExistence(timeout: 10))
        // Leva o post-it para o vazio à direita do vizinho, onde o canto tem espaço para crescer. O destino sai do quadro do
        // vizinho, e não de um deslocamento fixo: com os cartões da régua nova, 700 pt punham o post-it fora da janela.
        let neighbor = app.buttons["Don't forget"].firstMatch
        XCTAssertTrue(neighbor.waitForExistence(timeout: 5))
        let grab = sticky.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let move = CGVector(dx: neighbor.frame.maxX + 40 - sticky.frame.minX, dy: neighbor.frame.minY - sticky.frame.minY)
        grab.click(forDuration: 0.3, thenDragTo: grab.withOffset(move))
        Thread.sleep(forTimeInterval: 0.5)
        let before = sticky.frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(before), "o post-it tem de ficar na janela: \(before)")
        XCTAssertEqual(before.width, 120, accuracy: 2, "o teste supõe zoom 1: \(before)")
        dragCorner(of: sticky, from: CGVector(dx: 0.97, dy: 0.03), by: CGVector(dx: 30, dy: -30))
        let after = sticky.frame
        attachScreenshot(of: app, named: "Post-it depois do arrasto pelo canto de cima, à direita")
        XCTAssertEqual(after.maxX, before.maxX + 30, accuracy: 4, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.minY, before.minY - 30, accuracy: 4, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.minX, before.minX, accuracy: 2, "antes: \(before), depois: \(after)")
        XCTAssertEqual(after.maxY, before.maxY, accuracy: 2, "antes: \(before), depois: \(after)")
    }

    /// Arrasta um canto do cartão, a partir de um ponto normalizado dele (por padrão o canto inferior direito, onde fica a alça),
    /// pelo deslocamento dado em pontos de tela.
    @MainActor
    private func dragCorner(of card: XCUIElement, from start: CGVector = CGVector(dx: 0.97, dy: 0.97), by offset: CGVector) {
        let corner = card.coordinate(withNormalizedOffset: start)
        corner.hover()
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(offset))
    }

    /// O quadro do elemento depois que parou de mudar (duas leituras iguais seguidas, até 2 s): a entrada da prévia anima.
    @MainActor
    private func settledFrame(of element: XCUIElement) -> CGRect {
        var last = element.frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.1)
            let current = element.frame
            if current == last { return current }
            last = current
        }
        return last
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// "Mover para o mural" tira o cartão de dentro da pasta e o devolve ao mural.
    @MainActor
    func testMovingCardOutOfFolderReturnsItToBoard() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)
        let back = app.buttons["Voltar"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))

        let thoughts = app.buttons["Thoughts"].firstMatch
        XCTAssertTrue(thoughts.waitForExistence(timeout: 5))
        thoughts.rightClick()
        app.menuItems["Mover para o mural"].click()
        XCTAssertTrue(thoughts.waitForNonExistence(timeout: 5), "o cartão sai da pasta")

        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        app.buttons["Alpha"].firstMatch.hover()
        XCTAssertTrue(app.buttons["Thoughts"].firstMatch.waitForExistence(timeout: 5), "o cartão aparece no mural")
    }

    /// O menu de contexto "Mover para a pasta" guarda um cartão solto na pasta escolhida, sem arrastar.
    @MainActor
    func testContextMenuStoresCardInFolder() throws {
        let app = launch()
        let alpha = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(alpha.waitForExistence(timeout: 10))
        alpha.rightClick()
        app.menuItems["Mover para a pasta"].hover()
        app.menuItems["ACME Premises"].click()

        // Afasta o ponteiro das pastas, para nenhuma prévia mostrar o cartão guardado.
        app.buttons["Today"].firstMatch.hover()
        XCTAssertTrue(app.buttons["Alpha"].waitForNonExistence(timeout: 3), "o cartão guardado sai do mural")

        app.buttons["ACME Premises"].firstMatch.click()
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Alpha"].waitForExistence(timeout: 5), "o cartão aparece dentro da pasta")
    }

    /// O menu de contexto também leva uma pasta para dentro de outra, e a pasta guardada abre como pasta.
    @MainActor
    func testContextMenuMovesFolderIntoFolder() throws {
        let app = launch()
        let acme = app.buttons["ACME Premises"].firstMatch
        XCTAssertTrue(acme.waitForExistence(timeout: 10))
        acme.rightClick()
        app.menuItems["Mover para a pasta"].hover()
        app.menuItems["44th Street"].click()

        // Afasta o ponteiro das pastas, para nenhuma prévia mostrar a pasta guardada.
        app.buttons["Today"].firstMatch.hover()
        XCTAssertTrue(app.buttons["ACME Premises"].waitForNonExistence(timeout: 3), "a pasta guardada sai do mural")

        app.buttons["44th Street"].firstMatch.click()
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        let inner = app.buttons["ACME Premises"].firstMatch
        XCTAssertTrue(inner.waitForExistence(timeout: 5), "a pasta aparece dentro da outra")
        inner.click()
        // A ACME do exemplo não tem nada dentro: abrir como pasta mostra o aviso de pasta vazia, que a
        // página de um item não tem.
        XCTAssertTrue(
            app.staticTexts["Pasta vazia"].firstMatch.waitForExistence(timeout: 5), "abre como pasta, não como página de item")
        XCTAssertTrue(app.buttons["Voltar"].exists)
    }

    @MainActor
    func testChecklistEntryToggles() throws {
        let app = launch()
        let list = app.buttons["Things I need"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        list.click()

        // A linha da lista é exposta como caixa de seleção (traço de alternância).
        let entry = app.checkBoxes["Sofa / sectional"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertEqual(entry.value as? String, "Não marcado")
        entry.click()
        XCTAssertEqual(entry.value as? String, "Marcado")
        XCTAssertTrue(app.staticTexts["1 de 28 marcados"].exists)
    }

    /// ⌘V com um vCard na área de transferência cria um cartão de contato com o nome da pessoa.
    @MainActor
    func testPastedVCardBecomesContactCard() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let vCard = "BEGIN:VCARD\nVERSION:3.0\nN:Mural;Beltrana;;;\nFN:Beltrana Mural\nEMAIL;TYPE=WORK:beltrana@example.com\nEND:VCARD\n"
        pasteboard.setData(Data(vCard.utf8), forType: NSPasteboard.PasteboardType("public.vcard"))
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["Contato, Beltrana Mural"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "o vCard colado deveria virar um cartão de contato")
        let attachment = XCTAttachment(screenshot: card.screenshot())
        attachment.name = "Cartão de contato"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPastedTextBecomesNoteAndSurvivesRelaunch() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("Comprar tinta azul", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.buttons["Comprar tinta azul"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.sheets.firstMatch.exists, "O texto entra no mural sem pedir o tipo")
        let card = app.buttons["Comprar tinta azul"].firstMatch
        card.rightClick()
        XCTAssertTrue(app.menuItems["StretchText"].firstMatch.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])

        app.terminate()
        let reopened = launch("-uiTestingKeep")
        XCTAssertTrue(
            reopened.buttons["Comprar tinta azul"].waitForExistence(timeout: 10), "a nota colada deveria continuar após reabrir")
    }

    /// Colar como card de texto, abrir a nota, recolher e reabrir um parágrafo no lugar.
    @MainActor
    func testPastedTextAsCardFoldsParagraphs() throws {
        let app = launch(preferences: ["-foldsNoteParagraphs", "YES"])
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("# Visita\n\nA visita é na segunda. Medir a parede norte.", forType: .string)
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["Visita"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o card de texto aparece no mural com o título do `#`")
        let control = app.descendants(matching: .any).matching(identifier: "card-fold-toggle").allElementsBoundByIndex
            .first { card.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        let toggle = try XCTUnwrap(control)
        XCTAssertEqual(toggle.label, "StretchText: ligado, Visita")
        toggle.click()
        XCTAssertEqual(toggle.label, "StretchText: desligado, Visita")
        XCTAssertFalse(app.descendants(matching: .any)["note-fold-toggle"].exists)
        toggle.click()
        card.click()
        let paragraph = app.buttons["stretch-0"].firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 5))
        XCTAssertEqual(paragraph.value as? String, "Parágrafo inteiro")
        XCTAssertTrue(paragraph.label.contains("Medir a parede norte"))
        paragraph.click()
        XCTAssertEqual(paragraph.value as? String, "Só a frase principal")
        paragraph.click()
        XCTAssertEqual(paragraph.value as? String, "Parágrafo inteiro")
    }

    /// "StretchText" no menu de uma nota de dois parágrafos de duas frases desliga a dobra só nela: a página mostra o
    /// texto inteiro, sem parágrafo dobrado, e o botão da página diz o estado no rótulo e liga a dobra de novo.
    @MainActor
    func testFoldParagraphsMenuShowsTheWholeNoteOnThePage() throws {
        // O ajuste global vai ligado só nesta execução: o teste não depende da preferência de quem o roda.
        let app = launch(preferences: ["-foldsNoteParagraphs", "YES"])
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(
            "# Dobra por nota\n\nPrimeira frase da nota. Segunda frase da nota.\n\nTerceira frase da nota. Quarta frase da nota.",
            forType: .string)
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["Dobra por nota"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o card de texto aparece no mural com o título do `#`")
        card.rightClick()
        let menuItem = app.menuItems["StretchText"].firstMatch
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5), "o menu da nota tem StretchText")
        menuItem.click()

        card.click()
        let toggle = { (state: String) in
            app.descendants(matching: .any).matching(
                NSPredicate(format: "identifier == 'note-fold-toggle' AND label == %@", "StretchText: \(state)")
            ).firstMatch
        }
        XCTAssertTrue(toggle("desligado").waitForExistence(timeout: 5), "a página diz no rótulo que a dobra está desligada")
        XCTAssertFalse(app.buttons["stretch-0"].firstMatch.exists, "sem a dobra, nenhum parágrafo fica dobrado")
        let whole = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "Quarta frase da nota")).firstMatch
        XCTAssertTrue(whole.waitForExistence(timeout: 5), "a segunda frase do segundo parágrafo aparece sem abrir nada")

        toggle("desligado").click()
        XCTAssertTrue(toggle("ligado").waitForExistence(timeout: 5), "o botão da página liga a dobra de novo")
        let paragraph = app.buttons["stretch-0"].firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 5), "o controle do parágrafo volta")
        XCTAssertEqual(paragraph.value as? String, "Parágrafo inteiro")
        paragraph.click()
        toggle("ligado").click()
        XCTAssertFalse(paragraph.exists)
        toggle("desligado").click()
        XCTAssertEqual(paragraph.value as? String, "Só a frase principal", "a escolha manual foi preservada")
    }

    /// Como o “Copiar Link” do Safari: o endereço e o nome da página no mesmo item da área de transferência.
    @MainActor
    func testPastedLinkBecomesLinkCardAndSurvivesRelaunch() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let entry = NSPasteboardItem()
        entry.setString("https://example.com/mural-teste", forType: .URL)
        entry.setString("Página de teste Mural", forType: NSPasteboard.PasteboardType("public.url-name"))
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([entry])
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(
            app.buttons["Página de teste Mural"].waitForExistence(timeout: 5), "⌘V com um endereço deveria criar um cartão de link")

        app.terminate()
        let reopened = launch("-uiTestingKeep")
        XCTAssertTrue(
            reopened.buttons["Página de teste Mural"].waitForExistence(timeout: 10),
            "o cartão de link colado deveria continuar após reabrir")

        // O buscador falso dos testes de interface (sem rede) entrega o site "Exemplo", que o cartão expõe como
        // valor de acessibilidade. Vale se a prévia da primeira abertura foi gravada e se foi buscada de novo.
        let card = reopened.buttons["Página de teste Mural"]
        let fetched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Exemplo"), object: card)
        XCTAssertEqual(
            XCTWaiter().wait(for: [fetched], timeout: 10), .completed,
            "a prévia do cartão de link deveria ser buscada pelo buscador falso e mostrar o site Exemplo")
    }

    /// Abrir o cartão de link mostra a página dentro do app. Nos testes de interface a página é um HTML local de
    /// exemplo, sem rede; "Página anterior" é a pílula do histórico da página, e "Voltar" sai do detalhe.
    @MainActor
    func testLinkDetailShowsLivePage() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let entry = NSPasteboardItem()
        entry.setString("https://example.com/mural-teste", forType: .URL)
        entry.setString("Página de teste Mural", forType: NSPasteboard.PasteboardType("public.url-name"))
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([entry])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Página de teste Mural"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com um endereço deveria criar um cartão de link")

        card.click()
        let back = app.buttons["Voltar"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "abrir o cartão leva ao detalhe")
        XCTAssertTrue(app.buttons["Página anterior"].waitForExistence(timeout: 5), "a pílula do link tem o histórico da página")
        XCTAssertTrue(app.buttons["Abrir no navegador"].exists)

        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 10), "a página deveria aparecer dentro do app")
        let title = web.descendants(matching: .any).matching(
            NSPredicate(
                format: "label CONTAINS %@ OR value CONTAINS %@ OR title CONTAINS %@", "Página de exemplo", "Página de exemplo",
                "Página de exemplo")
        ).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "o texto da página local de exemplo deveria estar no conteúdo web")

        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Voltar sai do detalhe")
        XCTAssertTrue(app.buttons["Página de teste Mural"].waitForExistence(timeout: 5), "o cartão continua no mural")
    }

    @MainActor
    func testPastedImageFileOpensWithMetadata() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let url = try Self.makePNG(named: "foto-teste")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["foto-teste"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com arquivo de imagem deveria criar um cartão")
        // Para conferir a folha de trás da foto.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Foto com folha atrás"
        shot.lifetime = .keepAlways
        add(shot)
        card.click()
        // Rótulo e valor formam um só elemento de acessibilidade: "RESOLUTION, 40 × 30".
        let resolution = app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "40 × 30")).firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 5), "detalhe da imagem mostra a resolução lida do arquivo")
    }

    /// Foto › Adicionar Título…: a folha pede o título, o menu passa a dizer Editar Título… e a faixa do cartão o mostra (captura anexada).
    @MainActor
    func testPhotoTitleIsAddedFromMenu() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makePNG(named: "foto-titulo", width: 200, height: 150)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["foto-titulo"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com arquivo de imagem cria o cartão")

        card.rightClick()
        XCTAssertFalse(app.menuItems["Renomear…"].firstMatch.exists, "foto não oferece Renomear…")
        app.menuItems["Adicionar Título…"].firstMatch.click()
        let field = app.textFields["Título"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a folha pede o título")
        XCTAssertEqual(field.value as? String ?? "", "", "o nome do arquivo não vira o título")
        field.click()
        field.typeText("Praia de manhã\r")

        let titled = app.buttons["Praia de manhã"].firstMatch
        XCTAssertTrue(titled.waitForExistence(timeout: 5), "o cartão passa a ter o título dado")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "foto-com-titulo"
        shot.lifetime = .keepAlways
        add(shot)
        titled.rightClick()
        XCTAssertTrue(app.menuItems["Editar Título…"].firstMatch.waitForExistence(timeout: 5), "agora o menu diz Editar Título…")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Ponteiro parado sobre um cartão de vídeo toca a prévia dentro dele; ao sair, ela some.
    @MainActor
    func testHoveringVideoCardPlaysPreview() async throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let url = try await Self.makeVideo(named: "video-teste")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["video-teste"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "⌘V com arquivo de vídeo deveria criar um cartão")
        scrollToHittable(card, in: app)
        // O estado da prévia sai no valor de acessibilidade do próprio cartão.
        let value = { card.value as? String ?? "" }
        XCTAssertTrue(value().contains("Vídeo"), "o cartão diz que é vídeo: \(value())")
        XCTAssertFalse(value().contains("prévia"), "sem o ponteiro, o cartão mostra só a miniatura: \(value())")

        // O ponteiro pode ter parado perto do cartão (o colar não o move) ou o app pode não estar na frente: a prévia para ao
        // sair do app (`didResignActive`) e só começa com uma ENTRADA do ponteiro. Por isso: app na frente, ponteiro fora do
        // cartão e, só então, sobre ele.
        app.activate()
        hoverTitlebar(of: app)
        card.hover()
        // Primeiro a prévia começa a carregar (o `onHover` chegou); depois fica pronta, com o primeiro quadro desenhável.
        let isLoading = expectation(for: NSPredicate(format: "value CONTAINS %@", "prévia"), evaluatedWith: card)
        await fulfillment(of: [isLoading], timeout: 10)
        let isReady = expectation(for: NSPredicate(format: "value CONTAINS %@", "prévia pronta"), evaluatedWith: card)
        await fulfillment(of: [isReady], timeout: 15)
        // O vídeo de teste é cinza: amarelo no cartão é o espaço reservado que o SwiftUI desenha no lugar da view do AppKit.
        let playing = card.screenshot()
        let shot = XCTAttachment(screenshot: playing)
        shot.name = "Prévia de vídeo tocando no mural"
        shot.lifetime = .keepAlways
        add(shot)
        let yellow = Self.placeholderYellowFraction(playing.image)
        XCTAssertLessThan(yellow, 0.05, "o cartão mostra o quadro amarelo de proibido: \(Int(yellow * 100)) % de amarelo")

        hoverTitlebar(of: app)
        let stopped = expectation(for: NSPredicate(format: "NOT (value CONTAINS %@)", "prévia"), evaluatedWith: card)
        await fulfillment(of: [stopped], timeout: 5)
    }

    /// O cartão colado cai abaixo da janela de 800 pt no mural de exemplo: rola o mural até ele ficar clicável.
    @MainActor
    private func scrollToHittable(_ card: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !card.isHittable {
            app.windows.firstMatch.scroll(byDeltaX: 0, deltaY: -300)
        }
        XCTAssertTrue(card.isHittable, "o cartão deveria ficar à vista depois de rolar: \(card.frame)")
    }

    /// Leva o ponteiro para a barra de título, onde nunca há cartão, para tirá-lo de cima de qualquer um.
    @MainActor
    private func hoverTitlebar(of app: XCUIApplication) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).hover()
    }

    /// Fração dos pixels da imagem no amarelo vivo do espaço reservado do SwiftUI (vermelho e verde altos, azul baixo).
    private static func placeholderYellowFraction(_ image: NSImage) -> Double {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return 0 }
        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, width * height > 0 else { return 0 }
        let yellow = stride(from: 0, to: bytes.count, by: 4).filter { i in
            bytes[i] > 200 && bytes[i + 1] > 170 && bytes[i + 2] < 90
        }.count
        return Double(yellow) / Double(width * height)
    }

    /// O cartão de vídeo em repouso leva um selo de play permanente (o ícone central é branco e some sobre um quadro claro) e
    /// diz "Vídeo" à acessibilidade.
    @MainActor
    func testVideoCardShowsPlayBadge() async throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let url = try await Self.makeVideo(named: "video-teste")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["video-teste"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "⌘V com arquivo de vídeo deveria criar um cartão")
        scrollToHittable(card, in: app)
        hoverTitlebar(of: app)
        // O selo é só desenho (a prova de pixels está em VideoBadgeTests); o cartão diz o tipo, sem prévia em repouso.
        let spoken = card.value as? String ?? ""
        XCTAssertTrue(spoken.contains("Vídeo"), "o valor do cartão deveria dizer vídeo: \(spoken)")
        XCTAssertFalse(spoken.contains("prévia"), "em repouso não há prévia: \(spoken)")

        let shot = XCTAttachment(screenshot: card.screenshot())
        shot.name = "cartao-de-video"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Colar com uma pasta aberta põe o conteúdo dentro dela; com notas e imagem
    /// juntas, a coleção mostra as duas grades lado a lado.
    @MainActor
    func testPastingImageIntoFolderShowsBothColumns() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))

        let url = try Self.makePNG(named: "foto-na-pasta")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)

        XCTAssertTrue(app.buttons["foto-na-pasta"].waitForExistence(timeout: 5), "a imagem colada entra na pasta aberta")
        XCTAssertTrue(app.buttons["Meeting Notes – Andrea and Jasmine"].exists, "as notas continuam ao lado")
        XCTAssertEqual(app.state, .runningForeground, "o app continua aberto")
    }

    /// Abas como no Safari: "+" cria o mural B numa aba nova, a aba do rascunho volta com o conteúdo no mesmo
    /// lugar, tudo numa janela só, e ⌘W fecha a aba ativa.
    @MainActor
    func testTabsCreateBoardAndReturnWithoutDuplicatingWindows() throws {
        let app = launch()
        let cottage = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(cottage.waitForExistence(timeout: 10))
        let window = app.windows.containing(.button, identifier: "The Cottage").firstMatch
        let before = CGPoint(x: cottage.frame.minX - window.frame.minX, y: cottage.frame.minY - window.frame.minY)
        let tabs = app.buttons.matching(identifier: "board-tab")
        XCTAssertEqual(tabs.count, 1, "o rascunho abre numa aba")

        let newBoard = app.buttons["new-board-button"].firstMatch
        XCTAssertTrue(newBoard.waitForExistence(timeout: 5), "o + fica na barra da janela")
        newBoard.click()
        let name = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Mural B\r")

        let tabB = tabs.matching(NSPredicate(format: "label == %@", "Mural B")).firstMatch
        XCTAssertTrue(tabB.waitForExistence(timeout: 10), "o mural B abre numa aba nova")
        XCTAssertTrue(tabB.isSelected, "a aba nova fica ativa")
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(app.windows.count, 1, "abas, não janelas")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "Duas abas"
        shot.lifetime = .keepAlways
        add(shot)

        tabs.matching(NSPredicate(format: "label == %@", "Rascunho de exemplo")).firstMatch.click()
        XCTAssertTrue(cottage.waitForExistence(timeout: 5))
        XCTAssertEqual(app.windows.count, 1, "voltar à aba não cria outra janela")
        let after = CGPoint(x: cottage.frame.minX - window.frame.minX, y: cottage.frame.minY - window.frame.minY)
        XCTAssertEqual(after.x, before.x, accuracy: 4, "o rascunho volta igual")
        XCTAssertEqual(after.y, before.y, accuracy: 4, "o rascunho volta igual")

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(cottage.waitForNonExistence(timeout: 5), "⌘W fecha a aba do rascunho")
        XCTAssertEqual(tabs.count, 1)
        XCTAssertTrue(tabB.isSelected, "a aba que sobrou fica ativa")
    }

    /// O tema é de cada mural: escolhido no popover da barra, fica com a aba, não vaza para outro mural e sobrevive a
    /// fechar e reabrir o app.
    @MainActor
    func testBoardThemeFollowsTheTab() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let tabs = app.buttons.matching(identifier: "board-tab")
        let theme = app.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 5), "o botão de tema fica na barra da janela")
        func currentTheme(_ button: XCUIElement = theme) -> String { button.value as? String ?? "" }
        XCTAssertEqual(currentTheme(), "Padrão (Neutro)")

        theme.click()
        let warm = app.descendants(matching: .any)["theme-warm"].firstMatch
        XCTAssertTrue(warm.waitForExistence(timeout: 5), "o popover lista as paletas")
        warm.click()
        let becameWarm = NSPredicate { _, _ in currentTheme() == "Quente" }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: becameWarm, object: nil)], timeout: 5), .completed,
            "o botão deveria dizer o tema escolhido")
        app.typeKey(.escape, modifierFlags: [])

        // Outro mural começa com o padrão do app.
        app.buttons["new-board-button"].firstMatch.click()
        let name = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Mural B\r")
        let tabB = tabs.matching(NSPredicate(format: "label == %@", "Mural B")).firstMatch
        XCTAssertTrue(tabB.waitForExistence(timeout: 10))
        let backToDefault = NSPredicate { _, _ in currentTheme() == "Padrão (Neutro)" }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: backToDefault, object: nil)], timeout: 5), .completed,
            "o mural B não herda o tema do outro")

        // Voltar ao primeiro traz o tema dele.
        tabs.matching(NSPredicate(format: "label == %@", "Rascunho de exemplo")).firstMatch.click()
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: becameWarm, object: nil)], timeout: 5), .completed,
            "voltar à aba traz o tema do mural")

        // Sem espera fixa: o app grava o estado pendente ao encerrar, e o que se espera abaixo é o valor reaparecer depois de
        // reabrir (com a espera de até 10 s do relançamento).
        app.terminate()
        let reopened = launch("-uiTestingKeep")
        let reopenedTheme = reopened.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(reopenedTheme.waitForExistence(timeout: 10))
        let stillWarm = NSPredicate { _, _ in currentTheme(reopenedTheme) == "Quente" }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: stillWarm, object: nil)], timeout: 10), .completed,
            "o tema continua depois de reabrir o app")
    }

    /// A grade de temas dos Ajustes muda o padrão do app: a amostra escolhida fica marcada (traço "selecionado") e o mural
    /// sem tema próprio passa a segui-la. As preferências dos testes ficam gravadas entre execuções, então o neutro volta
    /// antes de qualquer conferência: uma falha no meio não deixa o padrão trocado para os outros testes.
    @MainActor
    func testSettingsThemeGridChangesTheDefault() throws {
        let app = launch()
        let theme = app.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        app.typeKey(",", modifierFlags: .command)
        let general = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", "Geral", "Geral"))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 10), "a aba Geral dos Ajustes deveria existir")
        general.click()
        let lavender = app.buttons["settings-theme-lavender"].firstMatch
        let neutral = app.buttons["settings-theme-neutral"].firstMatch
        XCTAssertTrue(lavender.waitForExistence(timeout: 5), "a grade lista as paletas novas")
        // A aba Geral é alta: em tela pequena a grade pode ficar fora da tela. Rola o formulário até a amostra aparecer
        // antes de decidir pular o teste.
        func reveal(_ swatch: XCUIElement) {
            let form = app.scrollViews.containing(.button, identifier: swatch.identifier).firstMatch
            for _ in 0..<8 where !swatch.isHittable {
                (form.exists ? form : app.windows.firstMatch).scroll(byDeltaX: 0, deltaY: -200)
            }
        }
        // As preferências dos testes ficam gravadas entre execuções: grava o Neutro antes de conferir o início.
        reveal(neutral)
        try XCTSkipUnless(neutral.isHittable, "o neutro está fora da tela: \(neutral.frame)")
        if !neutral.isSelected { neutral.click() }
        XCTAssertTrue(neutral.isSelected, "o neutro é o padrão dos testes")
        reveal(lavender)
        try XCTSkipUnless(lavender.isHittable, "a amostra está fora da tela: \(lavender.frame)")

        lavender.click()
        // O tema padrão é uma preferência real do app: o neutro volta a ser o padrão em qualquer desfecho (idempotente).
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            let neutral = app.buttons["settings-theme-neutral"].firstMatch
            guard neutral.exists, !neutral.isSelected else { return }
            reveal(neutral)
            if neutral.isHittable { neutral.click() }
        }
        let followed = NSPredicate { _, _ in (theme.value as? String) == "Padrão (Lavanda)" }
        let mural = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: followed, object: nil)], timeout: 5)
        let lavenderSelected = lavender.isSelected
        let neutralDeselected = !neutral.isSelected

        neutral.click()
        let restored = NSPredicate { _, _ in neutral.isSelected }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 5), .completed,
            "o neutro deveria voltar a ser o padrão")
        XCTAssertTrue(lavenderSelected, "a amostra escolhida fica marcada")
        XCTAssertTrue(neutralDeselected, "só uma amostra fica marcada")
        XCTAssertEqual(mural, .completed, "o mural sem tema próprio segue o padrão novo")
        app.typeKey("w", modifierFlags: .command)
    }

    /// "Personalizado…" no fim da grade escolhe o tema próprio e abre o editor: mexer no controle de saturação muda a receita
    /// e o padrão do app passa a ser o tema próprio. O neutro volta ao fim, e a saturação gravada volta ao valor de antes
    /// (o editor grava a receita nas preferências dos testes, que ficam entre execuções).
    @MainActor
    func testSettingsCustomThemeSlidersChangeTheDefault() throws {
        let app = launch()
        let theme = app.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        app.typeKey(",", modifierFlags: .command)
        let general = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", "Geral", "Geral"))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 10), "a aba Geral dos Ajustes deveria existir")
        general.click()
        let custom = app.buttons["settings-theme-custom"].firstMatch
        let neutral = app.buttons["settings-theme-neutral"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5), "a grade termina em Personalizado…")
        func reveal(_ element: XCUIElement) {
            let form = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
            for _ in 0..<8 where !element.isHittable {
                (form.exists ? form : app.windows.firstMatch).scroll(byDeltaX: 0, deltaY: -200)
            }
        }
        reveal(neutral)
        try XCTSkipUnless(neutral.isHittable, "o neutro está fora da tela: \(neutral.frame)")
        if !neutral.isSelected { neutral.click() }
        XCTAssertTrue(neutral.isSelected, "o neutro é o padrão dos testes")
        reveal(custom)
        try XCTSkipUnless(custom.isHittable, "a amostra está fora da tela: \(custom.frame)")

        custom.click()
        // O tema padrão é uma preferência real do app: o neutro volta a ser o padrão em qualquer desfecho (idempotente).
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            let neutral = app.buttons["settings-theme-neutral"].firstMatch
            guard neutral.exists, !neutral.isSelected else { return }
            reveal(neutral)
            if neutral.isHittable { neutral.click() }
        }
        let followed = NSPredicate { _, _ in (theme.value as? String) == "Padrão (Personalizado)" }
        let followsCustom = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: followed, object: nil)], timeout: 5)
        let customSelected = custom.isSelected

        let saturation = app.sliders["settings-theme-custom-saturation"].firstMatch
        let sliderAppeared = saturation.waitForExistence(timeout: 5)
        let wheelAppeared = app.descendants(matching: .any)["settings-theme-custom-wheel"].firstMatch.exists
        var changed = false
        var beforeDescription = ""
        if sliderAppeared {
            // O formulário agrupado dos Ajustes é preguiçoso: fora da área visível o elemento pode até deixar de existir até rolar.
            let form = app.scrollViews.containing(.any, identifier: saturation.identifier).firstMatch
            func scrollForm(to target: XCUIElement, defaultKey: XCUIKeyboardKey) {
                for _ in 0..<6 where !(target.exists && target.isHittable) {
                    let key: XCUIKeyboardKey
                    if target.exists, form.exists {
                        key = target.frame.midY < form.frame.minY ? .pageUp : .pageDown
                    } else {
                        key = defaultKey
                    }
                    app.typeKey(key, modifierFlags: [])
                    RunLoop.current.run(until: Date().addingTimeInterval(0.4))
                }
            }
            scrollForm(to: saturation, defaultKey: .pageDown)
            // O valor do controle chega ao teste como número (0...0,6); o texto falado ("N por cento") é só do VoiceOver.
            func saturationValue() -> Double? {
                (saturation.value as? NSNumber)?.doubleValue
                    ?? (saturation.value as? String).flatMap {
                        Double($0.split(separator: " ").first.map(String.init) ?? "")
                    }.map { $0 > 1 ? $0 / 100 : $0 }
            }
            let before = saturationValue()
            beforeDescription = before.map { String(format: "%.2f", $0) } ?? String(describing: saturation.value)
            let normalized = (before ?? 0.3) / 0.6
            saturation.adjust(toNormalizedSliderPosition: normalized < 0.5 ? 0.9 : 0.1)
            let moved = NSPredicate { _, _ in
                guard let current = saturationValue(), let before else { return false }
                return abs(current - before) > 0.005
            }
            changed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5) == .completed
            if let before { saturation.adjust(toNormalizedSliderPosition: before / 0.6) }
            scrollForm(to: neutral, defaultKey: .pageUp)
        }

        reveal(neutral)
        neutral.click()
        let restored = NSPredicate { _, _ in neutral.isSelected }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 5), .completed,
            "o neutro deveria voltar a ser o padrão")
        XCTAssertTrue(customSelected, "a amostra escolhida fica marcada")
        XCTAssertEqual(followsCustom, .completed, "o mural sem tema próprio segue o tema próprio")
        XCTAssertTrue(sliderAppeared, "escolher Personalizado… mostra o controle de saturação")
        XCTAssertTrue(wheelAppeared, "e a roda de cor")
        XCTAssertTrue(changed, "mexer no controle muda a saturação (era \(beforeDescription))")
        app.typeKey("w", modifierFlags: .command)
    }

    /// O coração da barra favorita o mural da aba, e o favorito continua depois de fechar e reabrir o app.
    @MainActor
    func testFavoriteButtonPersistsAcrossRelaunch() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let favorite = app.buttons["toolbar-favorite"].firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "o coração fica na barra da janela")
        func state(_ button: XCUIElement = favorite) -> String { button.value as? String ?? "" }
        func wait(_ expected: String, for button: XCUIElement, timeout: TimeInterval = 5) -> Bool {
            let predicate = NSPredicate { _, _ in state(button) == expected }
            return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
        }
        XCTAssertTrue(wait("Não", for: favorite), "o coração começa desmarcado")
        XCTAssertEqual(favorite.label, "Favorito")

        favorite.click()
        XCTAssertTrue(wait("Sim", for: favorite), "o coração deveria marcar o mural como favorito")
        XCTAssertEqual(favorite.label, "Favorito", "o rótulo não muda com o estado")

        // Sem espera fixa: o índice é gravado ao encerrar, e o valor que reaparece depois de reabrir prova a gravação.
        app.terminate()
        let reopened = launch("-uiTestingKeep")
        let reopenedFavorite = reopened.buttons["toolbar-favorite"].firstMatch
        XCTAssertTrue(reopenedFavorite.waitForExistence(timeout: 10))
        XCTAssertTrue(wait("Sim", for: reopenedFavorite, timeout: 10), "o favorito continua depois de reabrir o app")

        // Desfavorita para não deixar o estado para os outros testes.
        reopenedFavorite.click()
        XCTAssertTrue(wait("Não", for: reopenedFavorite), "clicar de novo tira dos favoritos")
    }

    /// O botão desfazer da barra devolve o cartão movido, e o refazer fica habilitado depois.
    @MainActor
    func testUndoButtonUndoesAMove() throws {
        let app = launch()
        let card = app.buttons["Things I need"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let undo = app.buttons["toolbar-undo"].firstMatch
        let redo = app.buttons["toolbar-redo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "o desfazer fica na barra da janela")
        XCTAssertTrue(redo.exists)
        XCTAssertFalse(undo.isEnabled, "sem nada para desfazer, o botão fica desabilitado")
        XCTAssertFalse(redo.isEnabled)
        let before = card.frame

        drag(card, dx: 40, dy: 200)
        let moved = card.frame
        XCTAssertEqual(moved.minX - before.minX, 40, accuracy: 4)
        let enabled = NSPredicate { _, _ in undo.isEnabled }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: nil)], timeout: 5), .completed,
            "depois de mover, o desfazer deveria ficar habilitado")
        XCTAssertFalse(redo.isEnabled)

        undo.click()
        let returned = NSPredicate { _, _ in
            abs(card.frame.minX - before.minX) < 4 && abs(card.frame.minY - before.minY) < 4
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: returned, object: nil)], timeout: 5), .completed,
            "o botão deveria devolver o cartão ao lugar")
        let redoEnabled = NSPredicate { _, _ in redo.isEnabled }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: redoEnabled, object: nil)], timeout: 5), .completed,
            "depois de desfazer, o refazer deveria ficar habilitado")
    }

    /// Folha de nome: Esc fecha sem criar nada, e nome + Return cria exatamente um mural (Return não dispara a ação duas vezes).
    @MainActor
    func testNameSheetEscapeCancelsAndReturnCreatesOneBoard() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let tabs = app.buttons.matching(identifier: "board-tab")
        XCTAssertEqual(tabs.count, 1)

        app.buttons["new-board-button"].firstMatch.click()
        let name = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Mural Esc")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(name.waitForNonExistence(timeout: 5), "Esc fecha a folha")
        XCTAssertEqual(tabs.count, 1, "Esc não cria mural")

        app.buttons["new-board-button"].firstMatch.click()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Mural Um\r")
        let created = tabs.matching(NSPredicate(format: "label == %@", "Mural Um")).firstMatch
        XCTAssertTrue(created.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(tabs.count, 2, "Return cria um só mural")
        XCTAssertEqual(tabs.matching(NSPredicate(format: "label == %@", "Mural Um")).count, 1)
    }

    /// Cor pelo menu do botão direito, como as tags do Finder: a fileira de cores aparece no menu, a cor
    /// escolhida vai para o cartão (lida pelo VoiceOver) e "Remover cor" a tira.
    @MainActor
    func testContextMenuColorsCard() throws {
        let app = launch()
        let cottage = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(cottage.waitForExistence(timeout: 10))
        cottage.rightClick()
        let red = openMenuColor("Vermelho", in: app)
        XCTAssertTrue(red.waitForExistence(timeout: 5), "a fileira de cores fica no menu do cartão")
        let menu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menu.name = "Menu com as cores"
        menu.lifetime = .keepAlways
        add(menu)
        red.click()
        XCTAssertEqual(cottage.value as? String, "7 itens, Cor: Vermelho")
        let tinted = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        tinted.name = "Pasta vermelha"
        tinted.lifetime = .keepAlways
        add(tinted)

        cottage.rightClick()
        let remove = app.menuItems["Remover cor"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "com cor, o menu oferece Remover cor")
        remove.click()
        XCTAssertEqual(cottage.value as? String, "7 itens")
    }

    /// Excluir mural pela barra lateral: o menu do botão direito pede confirmação, e o mural sai da lista e
    /// das abas (nos testes, apagado; no app, vai para o Lixo).
    @MainActor
    func testDeleteBoardFromSidebar() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["new-board-button"].firstMatch.click()
        let name = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Mural C\r")
        let tabC = app.buttons.matching(identifier: "board-tab")
            .matching(NSPredicate(format: "label == %@", "Mural C")).firstMatch
        XCTAssertTrue(tabC.waitForExistence(timeout: 10))

        app.buttons["murals-sidebar-button"].firstMatch.click()
        let entry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "saved-board-entry-", "Mural C"))
            .firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "o mural novo aparece na barra lateral")
        entry.rightClick()
        let deleteBoard = app.menuItems["sidebar-delete-board"].firstMatch
        XCTAssertTrue(deleteBoard.waitForExistence(timeout: 5), "o menu da linha oferece a ação de excluir este mural")
        deleteBoard.click()
        let confirm = app.buttons["Mover para o Lixo"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "apagar mural pede confirmação")
        confirm.click()

        XCTAssertTrue(entry.waitForNonExistence(timeout: 5), "o mural sai da barra lateral")
        XCTAssertFalse(tabC.exists, "e a aba dele fecha")
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 5), "a aba do rascunho assume")
    }

    /// Cor de uma vez nos cartões marcados com ⌘, pelas bolinhas da barra do seletor.
    @MainActor
    func testSelectionBarColorsMarkedCards() throws {
        let app = launch()
        let first = app.buttons["Design Philosophy"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCUIElement.perform(withKeyModifiers: .command) {
            first.click()
            second.click()
        }
        let colors = app.descendants(matching: .any)["selection-color"].firstMatch
        XCTAssertTrue(colors.waitForExistence(timeout: 5), "a barra do seletor oferece as cores")
        colors.buttons["Verde"].firstMatch.click()
        XCTAssertEqual(first.value as? String, "Cor: Verde")
        XCTAssertEqual(second.value as? String, "Cor: Verde")
        XCTAssertTrue(first.isSelected, "a marcação continua depois de dar a cor")
    }

    /// O mural abre com os cartões à vista, e não parado na folga antes deles.
    @MainActor
    func testBoardOpensWithCardsInView() throws {
        let app = launch()
        let card = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let inView = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in card.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [inView], timeout: 5), .completed, "os cartões deveriam estar à vista ao abrir o mural")
    }

    /// Filtro por cor: escolher uma cor na barra de filtros a destaca (o resto esmaece) e o botão diz qual.
    @MainActor
    func testColorFilterHighlightsChosenColor() throws {
        let app = launch()
        let cottage = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(cottage.waitForExistence(timeout: 10))
        cottage.rightClick()
        openMenuColor("Vermelho", in: app).click()
        XCTAssertEqual(cottage.value as? String, "7 itens, Cor: Vermelho")

        let filter = app.descendants(matching: .any)["color-filter"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 5), "a barra de filtros tem o filtro de cor")
        filter.click()
        let red = openMenuColor("Vermelho", in: app)
        XCTAssertTrue(red.waitForExistence(timeout: 5))
        red.click()
        XCTAssertEqual(filter.value as? String, "Vermelho")
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "Filtro vermelho"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Fechar a janela logo depois de colar (antes do salvamento automático) não perde o
    /// conteúdo: o fechamento real da janela grava, e a biblioteca reabre o mural do disco.
    @MainActor
    func testClosingWindowRightAfterPasteKeepsContent() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("Fechar sem perder", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.buttons["Fechar sem perder"].waitForExistence(timeout: 5))
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.buttons["The Cottage"].waitForNonExistence(timeout: 5), "⌘W fecha a última aba e a janela")

        // Como no Safari, o app continua aberto sem janela; ⇧⌘\ reabre com a lista de murais.
        app.typeKey("\\", modifierFlags: [.command, .shift])
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "a janela volta com a barra lateral")
        draftEntry.click()
        XCTAssertTrue(
            app.buttons["Fechar sem perder"].waitForExistence(timeout: 10),
            "a nota colada antes de fechar deveria voltar")
    }

    /// Barra de criação → Pasta: dá o nome, a pasta abre vazia e fica no mural ao voltar.
    @MainActor
    func testCreationBarCreatesFolder() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let newFolder = app.buttons["Pasta"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5), "no mural, a barra de criação oferece Pasta")
        newFolder.click()
        let name = app.textFields["Nome da pasta"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        // Sem acento: a digitação sintética perdia letras depois do "ê" (tecla morta).
        name.typeText("Viagem\r")

        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "a pasta nova abre por cima do mural")
        XCTAssertTrue(app.buttons["Pasta"].firstMatch.waitForExistence(timeout: 5), "dentro de uma pasta também se cria outra")

        app.buttons["Pasta"].firstMatch.click()
        let subName = app.textFields["Nome da pasta"].firstMatch
        XCTAssertTrue(subName.waitForExistence(timeout: 5))
        subName.click()
        subName.typeText("Sub\r")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "a subpasta abre por cima da pasta")

        back.click()
        XCTAssertTrue(app.buttons["Sub"].firstMatch.waitForExistence(timeout: 5), "a subpasta fica dentro de Viagem")
        XCTAssertTrue(back.exists, "ainda estamos dentro de Viagem")
        back.click()
        XCTAssertTrue(app.buttons["Viagem"].firstMatch.waitForExistence(timeout: 5), "a pasta fica no mural")
    }

    /// ⌘-clique marca vários cartões; a barra do seletor apaga todos de uma vez, com confirmação.
    @MainActor
    func testCommandClickSelectsAndDeletesCards() throws {
        let app = launch()
        let first = app.buttons["Design Philosophy"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)

        XCUIElement.perform(withKeyModifiers: .command) {
            first.click()
            second.click()
        }
        let bar = app.descendants(matching: .any)["selection-bar"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "com cartões marcados, a barra do seletor aparece")
        XCTAssertTrue(first.isSelected, "⌘-clique marca o cartão")
        XCTAssertTrue(second.isSelected)
        XCTAssertFalse(app.buttons["Voltar"].exists, "⌘-clique marca, não abre")

        app.buttons["Apagar…"].firstMatch.click()
        let confirm = app.buttons["Apagar"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "apagar vários pede confirmação")
        confirm.click()
        XCTAssertTrue(first.waitForNonExistence(timeout: 5), "os cartões marcados saem do mural")
        XCTAssertFalse(second.exists)
        XCTAssertTrue(app.buttons["The Cottage"].exists, "o resto do mural continua")
        // A barra sai com uma animação curta: espera em vez de conferir na hora.
        XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "sem nada marcado, a barra de criação volta")
    }

    /// Cartão › Mover Marcados para a Pasta: os cartões marcados saem do mural e aparecem dentro da pasta escolhida no menu.
    @MainActor
    func testMoveMarkedCardsToFolderFromCardMenu() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let newFolder = app.buttons["Pasta"].firstMatch
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5), "no mural, a barra de criação oferece Pasta")
        newFolder.click()
        let name = app.textFields["Nome da pasta"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("Viagem\r")
        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "a pasta nova abre por cima do mural")
        back.click()
        let folder = app.buttons["Viagem"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5), "a pasta fica no mural")

        let first = app.buttons["Design Philosophy"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)
        XCUIElement.perform(withKeyModifiers: .command) {
            first.click()
            second.click()
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["selection-bar"].firstMatch.waitForExistence(timeout: 5),
            "com cartões marcados, a barra do seletor aparece")

        app.revealedMenuBarItem("Cartão").click()
        let moveMenu = app.menuItems["Mover Marcados para a Pasta"]
        XCTAssertTrue(moveMenu.waitForExistence(timeout: 5))
        moveMenu.hover()
        let destination = app.menuItems["Viagem"]
        XCTAssertTrue(destination.waitForExistence(timeout: 5), "o submenu lista a pasta")
        destination.click()

        XCTAssertTrue(first.waitForNonExistence(timeout: 5), "os cartões marcados saem do mural")
        XCTAssertTrue(second.waitForNonExistence(timeout: 5))
        folder.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5), "a pasta abre")
        XCTAssertTrue(app.buttons["Design Philosophy"].firstMatch.waitForExistence(timeout: 5), "o cartão está dentro da pasta")
        XCTAssertTrue(app.buttons["Alpha"].firstMatch.waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "Pasta Viagem depois de mover os marcados"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Shift + arrastar no vazio do mural marca os cartões que o retângulo cruza; dá para colorir e apagar de uma vez.
    @MainActor
    func testShiftDragSelectsColorsAndDeletesCards() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let first = app.buttons["Design Philosophy"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)

        // Do vão logo abaixo de "Alpha" até o meio de "Design Philosophy": cruza os dois e mais nenhum.
        let start = point(in: window, x: second.frame.midX, y: second.frame.maxY + 8)
        let end = point(in: window, x: first.frame.midX, y: first.frame.minY + 20)
        XCUIElement.perform(withKeyModifiers: .shift) {
            start.click(forDuration: 0.3, thenDragTo: end)
        }

        let bar = app.descendants(matching: .any)["selection-bar"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "o retângulo marca e a barra do seletor aparece")
        XCTAssertTrue(first.isSelected, "o retângulo cruzou o primeiro cartão")
        XCTAssertTrue(second.isSelected, "e o segundo")
        XCTAssertFalse(app.buttons["The Cottage"].firstMatch.isSelected, "a pasta fora do retângulo fica de fora")
        XCTAssertFalse(app.buttons["Voltar"].exists, "o arrasto não abre nenhum cartão")

        app.descendants(matching: .any)["selection-color"].firstMatch.buttons["Verde"].firstMatch.click()
        XCTAssertEqual(first.value as? String, "Cor: Verde")
        XCTAssertEqual(second.value as? String, "Cor: Verde")

        app.buttons["Apagar…"].firstMatch.click()
        let confirm = app.buttons["Apagar"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "apagar vários pede confirmação")
        confirm.click()
        XCTAssertTrue(first.waitForNonExistence(timeout: 5), "os cartões marcados saem do mural")
        XCTAssertFalse(second.exists)
        XCTAssertTrue(app.buttons["The Cottage"].exists, "o resto do mural continua")
    }

    @MainActor
    func testMarkdownExportPreviewAndSelection() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Design Philosophy"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("e", modifierFlags: [.command, .shift])
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.buttons["Selecionar tudo"].firstMatch.click()
        let combined = sheet.checkBoxes["Reunir em um único documento"].firstMatch
        XCTAssertTrue(combined.waitForExistence(timeout: 5))
        combined.click()
        let preview = sheet.descendants(matching: .any)["markdown-export-preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        let save = sheet.buttons["markdown-export-save"].firstMatch
        XCTAssertTrue(save.isEnabled)
        sheet.buttons["Limpar seleção"].firstMatch.click()
        XCTAssertFalse(save.isEnabled)
        sheet.buttons["Cancelar"].firstMatch.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    /// Duas notas marcadas: "Exportar Markdown" na barra do seletor abre o painel de salvar da pasta, e cancelar não grava nada.
    @MainActor
    func testSelectionBarExportsTwoNotesAsMarkdownFolder() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let first = app.buttons["Design Philosophy"].firstMatch
        let second = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)

        let start = point(in: window, x: second.frame.midX, y: second.frame.maxY + 8)
        let end = point(in: window, x: first.frame.midX, y: first.frame.minY + 20)
        XCUIElement.perform(withKeyModifiers: .shift) {
            start.click(forDuration: 0.3, thenDragTo: end)
        }
        XCTAssertTrue(first.isSelected && second.isSelected, "o retângulo marca as duas notas")

        let export = app.buttons["selection-export-markdown"].firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 5), "com notas marcadas a barra tem Exportar Markdown")
        export.click()
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "exportar várias notas abre o painel de salvar a pasta")
        panel.buttons["Cancelar"].firstMatch.click()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "cancelar fecha o painel")
        XCTAssertTrue(app.descendants(matching: .any)["selection-bar"].firstMatch.exists, "a marcação continua")
    }

    /// Dentro da pasta, Shift + arrastar também marca: um retângulo pequeno que cruza só o cartão mais à esquerda.
    @MainActor
    func testShiftDragSelectsInsideFolder() throws {
        let app = launch()
        let window = app.windows.firstMatch
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        let titles = ["Meeting Notes – Andrea and Jasmine", "Thoughts", "Chairs and their Surroundings", "This week"]
        let cards = titles.map { app.buttons[$0].firstMatch }
        XCTAssertTrue(cards[0].waitForExistence(timeout: 5))
        // Espera a pasta terminar de abrir (os cartões param de se mover).
        Thread.sleep(forTimeInterval: 1)
        let leftmost = try XCTUnwrap(cards.filter(\.exists).min { $0.frame.minX < $1.frame.minX })

        let start = point(in: window, x: leftmost.frame.minX - 6, y: leftmost.frame.midY)
        let end = point(in: window, x: leftmost.frame.minX + 30, y: leftmost.frame.midY + 20)
        XCUIElement.perform(withKeyModifiers: .shift) {
            start.click(forDuration: 0.3, thenDragTo: end)
        }

        let bar = app.descendants(matching: .any)["selection-bar"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "o retângulo marca dentro da pasta")
        XCTAssertTrue(leftmost.isSelected, "o cartão cruzado fica marcado")
        XCTAssertEqual(cards.filter { $0.exists && $0.isSelected }.count, 1, "só ele")
        XCTAssertTrue(app.buttons["Voltar"].exists, "o arrasto não abre o cartão")
    }

    /// Dentro da pasta, arrastar um post-it o deixa onde foi solto, por cima das colunas, e o lugar volta ao reabrir o app.
    @MainActor
    func testDraggingStickyInsideFolderPlacesItFreely() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        clickAfterHover(folder)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        let sticky = app.buttons["This week"].firstMatch
        XCTAssertTrue(sticky.waitForExistence(timeout: 5))
        // Espera a pasta terminar de abrir (os cartões param de se mover).
        Thread.sleep(forTimeInterval: 1)
        let before = sticky.frame

        drag(sticky, dx: -100, dy: 220)

        // Aberto, o post-it entra no título da janela ("The Cottage › This week").
        let opened = NSPredicate(format: "title CONTAINS %@", "This week")
        XCTAssertFalse(app.windows.matching(opened).firstMatch.waitForExistence(timeout: 1), "arrastar não abre o post-it")
        let moved = sticky.frame
        XCTAssertEqual(moved.minX - before.minX, -100, accuracy: 4)
        XCTAssertEqual(moved.minY - before.minY, 220, accuracy: 4)

        // A janela pode abrir em outro lugar da tela: compara a posição dentro dela.
        let window = app.windows.firstMatch.frame
        let relative = CGPoint(x: moved.minX - window.minX, y: moved.minY - window.minY)

        app.terminate()
        let reopened = launch("-uiTestingKeep")
        if !reopened.buttons["Voltar"].exists {
            clickAfterHover(reopened.buttons["The Cottage"].firstMatch)
            XCTAssertTrue(reopened.buttons["Voltar"].waitForExistence(timeout: 5))
        }
        let again = reopened.buttons["This week"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5), "o post-it deveria continuar após reabrir")
        Thread.sleep(forTimeInterval: 1)
        let reopenedWindow = reopened.windows.firstMatch.frame
        XCTAssertEqual(again.frame.minX - reopenedWindow.minX, relative.x, accuracy: 4)
        XCTAssertEqual(again.frame.minY - reopenedWindow.minY, relative.y, accuracy: 4)

        again.click()
        XCTAssertTrue(
            reopened.windows.matching(opened).firstMatch.waitForExistence(timeout: 5), "o post-it solto continua abrindo")
    }

    /// Dentro da pasta, soltar um post-it sobre uma subpasta o guarda nela.
    @MainActor
    func testDroppingStickyOnSubfolderStoresIt() throws {
        let app = launch()
        // Prepara a subpasta: "44th Street" vai para dentro de "The Cottage", onde está o post-it "This week".
        let street = app.buttons["44th Street"].firstMatch
        XCTAssertTrue(street.waitForExistence(timeout: 10))
        street.rightClick()
        app.menuItems["Mover para a pasta"].hover()
        app.menuItems["The Cottage"].click()

        // Afasta o ponteiro das pastas, para nenhuma prévia mostrar a pasta guardada.
        app.buttons["Today"].firstMatch.hover()
        XCTAssertTrue(app.buttons["44th Street"].waitForNonExistence(timeout: 3), "a pasta guardada sai do mural")

        clickAfterHover(app.buttons["The Cottage"].firstMatch)
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 5))
        let subfolder = app.buttons["44th Street"].firstMatch
        let sticky = app.buttons["This week"].firstMatch
        XCTAssertTrue(subfolder.waitForExistence(timeout: 5), "a pasta guardada aparece dentro da outra")
        XCTAssertTrue(sticky.waitForExistence(timeout: 5))
        // Espera a pasta terminar de abrir (os cartões param de se mover).
        Thread.sleep(forTimeInterval: 1)

        // Do centro do post-it até o centro da subpasta.
        drag(sticky, dx: subfolder.frame.midX - sticky.frame.midX, dy: subfolder.frame.midY - sticky.frame.midY)

        XCTAssertTrue(app.buttons["This week"].waitForNonExistence(timeout: 5), "o post-it entra na subpasta")

        clickAfterHover(subfolder)
        let inside = NSPredicate(format: "title CONTAINS %@", "44th Street")
        XCTAssertTrue(app.windows.matching(inside).firstMatch.waitForExistence(timeout: 5), "a janela mostra a subpasta")
        XCTAssertTrue(app.buttons["This week"].firstMatch.waitForExistence(timeout: 5), "o post-it aparece dentro da subpasta")
    }

    /// Botão direito num cartão › Renomear…: a folha começa com o nome atual e o cartão passa a mostrar o novo.
    @MainActor
    func testContextMenuRenamesCard() throws {
        let app = launch()
        let folder = app.buttons["44th Street"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.rightClick()
        app.menuItems["Renomear…"].firstMatch.click()

        let name = app.textFields["Nome do cartão"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "renomear pede o nome")
        XCTAssertEqual(name.value as? String, "44th Street", "o campo começa com o nome atual")
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Obra da Rua 44\r")

        XCTAssertTrue(
            app.buttons["Obra da Rua 44"].firstMatch.waitForExistence(timeout: 5), "o cartão da pasta mostra o nome novo")
        XCTAssertFalse(app.buttons["44th Street"].exists)
    }

    /// A legenda é independente do nome e pode ser adicionada pelo menu de qualquer cartão.
    @MainActor
    func testContextMenuAddsCaptionToCard() throws {
        let app = launch()
        let card = app.buttons["Running list of stuff"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.rightClick()
        app.menuItems["Adicionar legenda…"].firstMatch.click()

        let caption = app.textFields["Legenda"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5), "adicionar legenda abre o campo")
        caption.click()
        caption.typeText("Contexto importante")
        app.buttons["Salvar"].firstMatch.click()

        let captionValue = NSPredicate(format: "value == %@", "Contexto importante")
        let captionWasPublished = XCTNSPredicateExpectation(predicate: captionValue, object: card)
        XCTAssertEqual(
            XCTWaiter.wait(for: [captionWasPublished], timeout: 5), .completed,
            "o cartão expõe a legenda como valor de acessibilidade")
        XCTAssertEqual(card.label, "Running list of stuff", "a legenda não substitui o nome do cartão")
    }

    /// Ponto da janela em coordenadas de tela (as de `frame`).
    @MainActor
    private func point(in window: XCUIElement, x: CGFloat, y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: x - window.frame.minX, dy: y - window.frame.minY))
    }

    /// Visualizar › Organizar Mural (⌃⌘O) arruma os cartões soltos sem sobreposição; ⌘Z devolve.
    @MainActor
    func testOrganizeBoardTilesCardsAndUndoes() throws {
        let app = launch()
        let note = app.buttons["Design Philosophy"].firstMatch
        let sticky = app.buttons["The idea is this"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertTrue(sticky.exists)
        // No exemplo reespaçado nada se sobrepõe: leva o post-it para o centro da nota, para Organizar ter o que separar.
        drag(sticky, dx: note.frame.midX - sticky.frame.midX, dy: note.frame.midY - sticky.frame.midY)
        let overlapping = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in note.frame.intersects(sticky.frame) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [overlapping], timeout: 5), .completed, "o post-it arrastado cobre parte da nota")
        XCTAssertTrue(app.menuItems["Organizar Mural"].exists, "o menu Visualizar oferece Organizar Mural")

        app.typeKey("o", modifierFlags: [.command, .control])
        let separated = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !note.frame.intersects(sticky.frame) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [separated], timeout: 5), .completed, "organizado, o sticker sai de cima da nota")
        // Títulos que só existem soltos no mural (os de dentro das pastas podem aparecer na prévia).
        let titles = [
            "Design Philosophy", "Alpha", "44th Street", "ACME Premises", "Today", "Running list of stuff",
            "The idea is this", "Don't forget",
        ]
        let frames = titles.map { app.buttons[$0].firstMatch.frame }
        for (index, frame) in frames.enumerated() {
            for other in frames.indices where other > index {
                XCTAssertFalse(frame.intersects(frames[other]), "\(titles[index]) cobre \(titles[other])")
            }
        }
        // Evidência visual do mosaico, guardada no .xcresult mesmo quando o teste passa.
        let organized = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        organized.name = "Mural organizado"
        organized.lifetime = .keepAlways
        add(organized)

        app.typeKey("z", modifierFlags: .command)
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in note.frame.intersects(sticky.frame) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed, "⌘Z devolve os cartões")
    }

    /// Arrasta o elemento a partir do centro: segura um instante e solta `dx`, `dy` pontos adiante.
    @MainActor
    private func drag(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.3, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    /// PNG gerado no teste, 40×30 se nada for dito: nenhum arquivo de imagem é versionado. As cores têm componentes RGB
    /// explícitos: uma cor do sistema (`.systemOrange`) não converte para o espaço do bitmap e deixaria todos os pixels
    /// transparentes, com o cartão da foto invisível nas capturas.
    private static func makePNG(named name: String, width: Int = 40, height: Int = 30) throws -> URL {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let orange = NSColor(deviceRed: 1, green: 0.58, blue: 0, alpha: 1)
        let indigo = NSColor(deviceRed: 0.35, green: 0.34, blue: 0.84, alpha: 1)
        for x in 0..<width {
            for y in 0..<height {
                rep.setColor(x < width / 2 ? orange : indigo, atX: x, y: y)
            }
        }
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
        try data.write(to: url)
        return url
    }

    /// Vídeo de 1 s (64×64, 30 quadros que mudam de cinza) gerado no teste: nenhum vídeo é versionado.
    private static func makeVideo(named name: String) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).mov")
        try? FileManager.default.removeItem(at: url)
        let side = 64
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side])
        let attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
            size: CVImageSize(width: side, height: side))
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: attributes)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            var pixels = try CVMutablePixelBuffer(attributes)
            pixels.accessUnsafeMutableRawPlaneBytes { planes in
                for plane in planes { memset(plane.bytes.baseAddress, Int32(40 + frame * 6), plane.bytes.count) }
            }
            try await receiver.append(CVReadOnlyPixelBuffer(pixels), with: CMTime(value: Int64(frame), timescale: 30))
        }
        receiver.finish()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "\(String(describing: writer.error))")
        return url
    }

    /// Colar uma imagem no corpo de uma nota a cita no Markdown e a mostra na leitura.
    @MainActor
    func testPastingImageIntoNoteShowsIt() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        app.typeText("Nota com foto")
        app.typeKey(.return, modifierFlags: [])

        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")

        let url = try Self.makePNG(named: "foto-na-nota")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try Data(contentsOf: url), forType: .png)
        app.typeKey("v", modifierFlags: .command)

        let cited = NSPredicate(format: "value CONTAINS %@", "![Imagem colada](")
        expectation(for: cited, evaluatedWith: body)
        waitForExpectations(timeout: 5)

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.images["Imagem colada"].waitForExistence(timeout: 5), "a imagem colada aparece na leitura")
    }

    /// ⌘V com uma imagem na página da nota, sem editar: a imagem entra no fim do corpo e aparece na leitura.
    @MainActor
    func testPastingImageIntoNoteWithoutEditingAppendsIt() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        app.typeText("Nota sem editar")
        app.typeKey(.return, modifierFlags: [])
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")
        app.typeText("Corpo")
        app.typeKey(.return, modifierFlags: .command)
        let edit = app.buttons["Editar"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "a nota volta para a leitura")

        let url = try Self.makePNG(named: "foto-sem-editar")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try Data(contentsOf: url), forType: .png)
        app.typeKey("v", modifierFlags: .command)

        XCTAssertTrue(app.images["Imagem colada"].waitForExistence(timeout: 5), "a imagem colada aparece na leitura")
        XCTAssertTrue(edit.exists, "colar não abre a edição")
    }

    /// Na edição da nota, "Formatado" mostra o `#` do corpo como título (sem o marcador, com a prévia por cima do campo) e "Markdown"
    /// devolve o foco do teclado ao campo.
    @MainActor
    func testNoteEditorFormattedModeShowsHeadingAndMarkdownReturnsFocus() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        app.typeText("Nota formatada")
        app.typeKey(.return, modifierFlags: [])
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")
        app.typeText("# Plano de viagem")

        let formatted = app.radioButtons.matching(NSPredicate(format: "label == %@", "Formatado")).firstMatch
        XCTAssertTrue(formatted.waitForExistence(timeout: 5), "o controle Markdown | Formatado aparece na edição")
        formatted.click()
        let heading = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR value == %@", "Plano de viagem", "Plano de viagem")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "o # vira texto de título, sem o marcador")
        // O XCUITest ainda lista o campo escondido (o estado de acessibilidade não chega a ele); o que se mede é o clique.
        XCTAssertFalse(body.isHittable, "a prévia fica por cima: o clique não chega ao campo do Markdown")
        // O campo escondido não recebe teclas: digitar na prévia não muda o texto nem tira a prévia da tela.
        app.typeText("zzz")
        XCTAssertTrue(heading.exists, "digitar na prévia não volta ao Markdown")

        app.radioButtons.matching(NSPredicate(format: "label == %@", "Markdown")).firstMatch.click()
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o campo do Markdown volta")
        XCTAssertTrue(body.isHittable, "o campo volta a receber o clique")
        XCTAssertEqual(body.value as? String, "# Plano de viagem", "o que foi digitado na prévia não entrou no texto")
        let focus = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in Self.isKeyboardFocused(body.debugDescription) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [focus], timeout: 5), .completed, "o foco do teclado volta ao campo")
    }

    /// Com o cursor ainda no título, a imagem colada vai para o fim do corpo e o título fica como estava.
    @MainActor
    func testPastingImageInNoteTitleGoesToBody() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        app.typeText("Nota com foto")
        // Compara com o que o campo recebeu, não com o digitado: o executor já mandou uma letra com ⌘ no meio.
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Título")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let typed = try XCTUnwrap(title.value as? String)
        XCTAssertFalse(typed.isEmpty, "o cursor começa no título da nota nova")

        let url = try Self.makePNG(named: "foto-no-titulo")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(try Data(contentsOf: url), forType: .png)
        app.typeKey("v", modifierFlags: .command)

        let cited = NSPredicate(format: "value CONTAINS %@", "![Imagem colada](")
        expectation(for: cited, evaluatedWith: body)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(title.value as? String, typed, "o título não recebe a imagem")

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.images["Imagem colada"].waitForExistence(timeout: 5), "a imagem colada aparece na leitura")
    }

    /// Return no título da nota (campo de até 3 linhas) não quebra o título: leva o cursor ao corpo.
    @MainActor
    func testReturnInNoteTitleMovesToBody() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Título")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeText("Titulo curto\r")
        app.typeText("corpo")
        // Não compara o texto inteiro: o digitar do executor às vezes perde uma letra (ver o teste da imagem colada).
        let typed = try XCTUnwrap(title.value as? String)
        XCTAssertTrue(typed.hasPrefix("Titulo"), "o título recebeu o que foi digitado")
        XCTAssertFalse(typed.contains("\n"), "Return não põe quebra de linha no título")
        // "rp" no meio: o digitar do executor às vezes perde a primeira letra.
        expectation(for: NSPredicate(format: "value CONTAINS %@", "rp"), evaluatedWith: body)
        waitForExpectations(timeout: 5)
    }

    /// O post-it novo abre com o cursor no texto: o que se digita entra nele.
    @MainActor
    func testNewStickyStartsWithCursorInText() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota adesiva"].firstMatch.click()
        let text = app.textViews["Texto da nota adesiva"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        app.typeText("Ligar para o pintor")

        let typed = NSPredicate(format: "value CONTAINS %@", "pintor")
        expectation(for: typed, evaluatedWith: text)
        waitForExpectations(timeout: 5)
    }

    /// Post-it e texto livre novos, criados pela barra de criar, nascem perto do meio da janela e já à vista: dá para clicar neles
    /// sem rolar o mural, também com o sticker novo ocupando o centro quando o texto livre nasce. Capturas no claro e no escuro.
    @MainActor
    func testNewStickerAndFreeTextAppearWithoutScrolling() throws {
        for appearance in ["light", "dark"] {
            let app = launch(preferences: ["-appAppearance", appearance])
            XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
            let window = app.windows.firstMatch

            app.buttons["Nota adesiva"].firstMatch.click()
            let text = app.textViews["Texto da nota adesiva"]
            XCTAssertTrue(text.waitForExistence(timeout: 5))
            // O digitar do executor às vezes perde uma letra ("Reado meio"): o teste procura pela segunda palavra.
            app.typeText("Recado meio")
            app.buttons["Voltar"].firstMatch.click()
            XCTAssertTrue(text.waitForNonExistence(timeout: 5), "voltou ao mural")
            let sticker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "meio", "cado")).firstMatch
            XCTAssertTrue(
                sticker.waitForExistence(timeout: 5),
                "o sticker novo está no mural; botões: \(app.buttons.allElementsBoundByIndex.prefix(60).map(\.label))")
            XCTAssertTrue(sticker.isHittable, "o sticker novo dá para clicar sem rolar")
            XCTAssertTrue(window.frame.contains(sticker.frame), "sticker em \(sticker.frame), janela \(window.frame)")

            app.buttons["Texto livre"].firstMatch.click()
            let sheet = app.sheets.firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            sheet.textViews.firstMatch.click()
            app.typeText("Nota solta")
            sheet.buttons["Salvar"].click()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
            let freeText = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "solta")).firstMatch
            XCTAssertTrue(freeText.waitForExistence(timeout: 5), "o texto livre novo está no mural")
            XCTAssertTrue(freeText.isHittable, "o texto livre novo dá para clicar sem rolar")
            XCTAssertTrue(window.frame.contains(freeText.frame), "texto em \(freeText.frame), janela \(window.frame)")
            XCTAssertFalse(freeText.frame.intersects(sticker.frame), "o texto livre não nasce por cima do sticker")

            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
            let shot = XCTAttachment(screenshot: window.screenshot())
            shot.name = "cartao-novo-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// Na página da nota, clicar na tarefa marca a caixa no texto, e a marca fica ao reabrir.
    @MainActor
    func testClickingTaskInNoteTogglesIt() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Nota"].firstMatch.click()
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        // Sem a letra "c" no que se digita: o executor de testes já mandou "c" com ⌘.
        app.typeText("Obra")
        app.typeKey(.return, modifierFlags: [])

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("- [ ] Pintar a porta\n- [x] Lixar o batente", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        let pasted = NSPredicate(format: "value CONTAINS %@", "Pintar a porta")
        expectation(for: pasted, evaluatedWith: body)
        waitForExpectations(timeout: 5)
        app.typeKey(.return, modifierFlags: .command)

        let task = app.descendants(matching: .any)["stretch-task-0"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertEqual(task.value as? String, "A fazer")
        task.click()
        expectation(for: NSPredicate(format: "value == %@", "Feita"), evaluatedWith: task)
        waitForExpectations(timeout: 5)

        app.buttons["Voltar"].firstMatch.click()
        let reopened = app.buttons["Obra"].firstMatch
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        reopened.click()
        let again = app.descendants(matching: .any)["stretch-task-0"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "value == %@", "Feita"), evaluatedWith: again)
        waitForExpectations(timeout: 5)
    }

    /// A folha de lembretes cria os cartões e a bolinha do cartão marca como concluído.
    @MainActor
    func testRemindersSheetAddsCardsAndToggles() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Lembretes…"].firstMatch.click()

        let list = app.staticTexts["Casa"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.click()
        let first = app.checkBoxes["Comprar pão"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.click()
        // "Pagar a luz" é concluído: aparece só com "Mostrar concluídos", e a linha fala o estado no rótulo ("..., concluído").
        app.checkBoxes["Mostrar concluídos"].click()
        let second = app.checkBoxes["Pagar a luz, concluído"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.click()
        app.buttons["reminder-picker-add"].click()

        XCTAssertTrue(app.buttons["Comprar pão"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pagar a luz"].firstMatch.exists)

        // O rótulo do botão leva o título do lembrete ("Marcar Comprar pão como concluído"): acha-se pelo id e pelo começo do rótulo.
        let toggle = app.buttons["reminder-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.click()
        let reopen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reabrir")).firstMatch
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
    }

    /// ⌘V com um álbum no formato que o app Música põe ao arrastar (dados sintéticos) cria o cartão de música, que
    /// continua depois de reabrir. O botão sobre a capa toca pela ponte falsa dos testes de interface, sem Apple
    /// Music, e a página lista as faixas falsas.
    @MainActor
    func testPastedMusicBecomesMusicCardAndPlays() throws {
        // Aparência forçada: a primeira captura é a clara mesmo num Mac em modo escuro.
        let app = launch(preferences: ["-appAppearance", "light"])
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let json = """
            {"id":"1000000001","type":"albums","href":"/v1/catalog/br/albums/1000000001",
             "attributes":{"name":"Álbum de Teste","artistName":"Banda de Teste","trackCount":3,
              "url":"https://music.apple.com/br/album/album-de-teste/1000000001",
              "artwork":{"url":"https://is1-ssl.mzstatic.com/capa/{w}x{h}bb.{f}","bgColor":"1f3a5f",
               "textColor1":"ffffff","textColor2":"c9d6e8"},
              "playParams":{"id":"1000000001","kind":"album"}}}
            """
        let entry = NSPasteboardItem()
        entry.setData(Data(json.utf8), forType: NSPasteboard.PasteboardType("com.apple.musicui.genericmusicitem"))
        entry.setString("https://music.apple.com/br/album/album-de-teste/1000000001", forType: .URL)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([entry])
        app.typeKey("v", modifierFlags: .command)

        let card = app.buttons["Álbum de Teste"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com um álbum do Música deveria criar um cartão de música")

        card.hover()
        let toggle = app.buttons["music-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "o botão de tocar deveria aparecer com o ponteiro sobre o cartão")
        toggle.click()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "Pausar"), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [playing], timeout: 5), .completed, "tocar deveria trocar o botão para Pausar")

        card.click()
        XCTAssertTrue(
            app.buttons["Tocar Faixa 1"].firstMatch.waitForExistence(timeout: 5), "a página deveria listar as faixas do álbum")
        // O selo oficial leva ao Apple Music; a captura da janela guarda a prova visual dele (aqui no claro, adiante no escuro).
        XCTAssertTrue(
            app.buttons["Ouça no Apple Music"].firstMatch.waitForExistence(timeout: 5), "a página mostra o selo do Apple Music")
        attachMusicPage(of: app, named: "pagina-de-musica-claro")

        // A janela volta onde estava: na página do cartão, que só existe se o cartão continuou no mural.
        app.terminate()
        let reopened = launch("-uiTestingKeep", preferences: ["-appAppearance", "dark"])
        XCTAssertTrue(
            reopened.buttons["Tocar Faixa 1"].firstMatch.waitForExistence(timeout: 10),
            "o cartão de música deveria continuar após reabrir, com a página dele restaurada")
        attachMusicPage(of: reopened, named: "pagina-de-musica-escuro")
        // Comparação do Swift, que trata "Á" composto e decomposto como iguais: o `==` do NSPredicate compara os códigos e não
        // achava o título que a página mostra.
        let titles = reopened.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }
        XCTAssertTrue(titles.contains("Álbum de Teste"), "a página restaurada mostra o título do álbum: \(titles)")
    }

    /// Anexa só a janela (nunca a tela inteira) e a guarda mesmo quando o teste passa.
    @MainActor
    private func attachMusicPage(of app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
