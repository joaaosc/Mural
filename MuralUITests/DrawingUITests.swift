import AppKit
import XCTest

/// Desenhar à mão livre no mural: escolher a ferramenta pelo menu Desenhar ou pela tecla, desenhar, apagar, limpar e desfazer.
/// A contagem de traços é lida no valor de acessibilidade do mural ("1 traço", "2 traços"; vazio sem tinta).
final class DrawingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    /// Sem abas, a janela abre com a barra lateral de murais: abre o rascunho de exemplo e fecha a barra, como em `MuralUITests`.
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

    /// O valor do mural sem tinta: vazio, para o VoiceOver não ler "0 traços".
    private static let noStrokes = ""

    /// O mural, com a contagem de traços no valor.
    @MainActor
    private func board(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews["board-canvas"].firstMatch
    }

    /// Espera o valor do mural chegar ao texto pedido ("1 traço").
    @MainActor
    private func expectStrokes(
        _ expected: String, in app: XCUIApplication, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let canvas = board(app)
        let reached = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (canvas.value as? String ?? "") == expected }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [reached], timeout: 5), .completed,
            "\(message): esperado \(expected), veio \(String(describing: canvas.value))", file: file, line: line)
    }

    /// Escolhe um item do menu Desenhar, abrindo o menu pela barra (oculta até o ponteiro chegar ao topo da tela).
    @MainActor
    private func chooseDrawMenu(_ title: String, in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems["Desenhar"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o menu Desenhar deveria estar na barra")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        let item = menu.menuItems[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "o item \(title) deveria estar no menu Desenhar")
        item.click()
    }

    /// Um ponto da janela, em proporção da largura e da altura.
    @MainActor
    private func spot(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Arrasta de um ponto a outro devagar, para o traço juntar vários pontos.
    @MainActor
    private func stroke(from start: XCUICoordinate, by offset: CGVector) {
        start.click(
            forDuration: 0.1, thenDragTo: start.withOffset(offset), withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)
    }

    /// Como `stroke`, mas com o Shift apertado ao soltar: a ferramenta continua ligada para o próximo gesto.
    @MainActor
    private func strokeKeepingTool(from start: XCUICoordinate, by offset: CGVector) {
        XCUIElement.perform(withKeyModifiers: .shift) { stroke(from: start, by: offset) }
    }

    /// Um ponto vazio do mural de exemplo: abaixo dos cartões, à direita da barra de criar cartões.
    @MainActor
    private func emptySpot(_ app: XCUIApplication) -> XCUICoordinate {
        spot(app, 0.62, 0.78)
    }

    @MainActor
    func testDrawingWithPencilUndoesAndRedoes() throws {
        let app = launch()
        expectStrokes(Self.noStrokes, in: app, "o mural de exemplo não tem tinta")

        chooseDrawMenu("Lápis", in: app)
        stroke(from: emptySpot(app), by: CGVector(dx: 180, dy: -40))
        expectStrokes("1 traço", in: app, "arrastar com o lápis desenha um traço")

        app.typeKey("z", modifierFlags: .command)
        expectStrokes(Self.noStrokes, in: app, "⌘Z tira o traço")
        app.typeKey("z", modifierFlags: [.command, .shift])
        expectStrokes("1 traço", in: app, "⇧⌘Z devolve o traço")
    }

    /// Depois de um gesto de desenho a ferramenta volta ao ponteiro (como o Esc): o segundo arrasto não desenha. Com Shift ao soltar,
    /// ela continua e o segundo arrasto desenha.
    @MainActor
    func testToolTurnsOffAfterOneStrokeUnlessShift() throws {
        let app = launch()
        let start = emptySpot(app)
        app.typeKey("p", modifierFlags: [])
        stroke(from: start, by: CGVector(dx: 160, dy: 0))
        expectStrokes("1 traço", in: app, "o primeiro arrasto desenha")
        stroke(from: start.withOffset(CGVector(dx: 0, dy: -40)), by: CGVector(dx: 160, dy: 0))
        expectStrokesStay("1 traço", in: app, "sem Shift a ferramenta já desligou: o segundo arrasto não desenha")

        app.typeKey("p", modifierFlags: [])
        strokeKeepingTool(from: start.withOffset(CGVector(dx: 0, dy: -80)), by: CGVector(dx: 160, dy: 0))
        expectStrokes("2 traços", in: app, "o traço com Shift desenha")
        stroke(from: start.withOffset(CGVector(dx: 0, dy: -120)), by: CGVector(dx: 160, dy: 0))
        expectStrokes("3 traços", in: app, "com Shift ao soltar a ferramenta continuou ligada")
    }

    @MainActor
    func testEraserRemovesTheStrokeItCrosses() throws {
        let app = launch()
        let start = emptySpot(app)
        app.typeKey("p", modifierFlags: [])
        stroke(from: start, by: CGVector(dx: 200, dy: 0))
        expectStrokes("1 traço", in: app, "a tecla P escolhe o lápis")

        app.typeKey("e", modifierFlags: [])
        // Cruza o traço de cima para baixo, no meio dele.
        stroke(from: start.withOffset(CGVector(dx: 100, dy: -40)), by: CGVector(dx: 0, dy: 80))
        expectStrokes(Self.noStrokes, in: app, "o apagador tira o traço que cruzou")

        app.typeKey("z", modifierFlags: .command)
        expectStrokes("1 traço", in: app, "⌘Z devolve o traço apagado")
    }

    @MainActor
    func testClearDrawingsAsksAndUndoes() throws {
        let app = launch()
        let start = emptySpot(app)
        app.typeKey("m", modifierFlags: [])
        stroke(from: start, by: CGVector(dx: 160, dy: 30))
        // A ferramenta volta ao ponteiro depois do primeiro traço: o segundo pede o marcador de novo.
        app.typeKey("m", modifierFlags: [])
        stroke(from: start.withOffset(CGVector(dx: 0, dy: 50)), by: CGVector(dx: 160, dy: -20))
        expectStrokes("2 traços", in: app, "dois traços de marcador")

        chooseDrawMenu("Limpar Desenhos…", in: app)
        let confirm = app.buttons["Limpar Desenhos"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "limpar pede confirmação")
        confirm.click()
        expectStrokes(Self.noStrokes, in: app, "confirmado, a tinta sai")

        app.typeKey("z", modifierFlags: .command)
        expectStrokes("2 traços", in: app, "⌘Z devolve todos os traços")
    }

    /// Com a ferramenta ativa, o clique numa pasta desenha em vez de abrir; Esc desliga a ferramenta e o clique volta a abrir.
    @MainActor
    func testEscapeLeavesToolAndCardsOpenAgain() throws {
        let app = launch()
        let folder = app.buttons["The Cottage"].firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        app.typeKey("p", modifierFlags: [])
        // Com Shift ao soltar a ferramenta continua ligada, e é o Esc que a desliga.
        XCUIElement.perform(withKeyModifiers: .shift) { folder.click() }
        expectStrokes("1 traço", in: app, "com o lápis, o clique na pasta vira um pingo de tinta")
        XCTAssertFalse(app.buttons["Voltar"].waitForExistence(timeout: 1), "e a pasta não abre")

        app.typeKey(.escape, modifierFlags: [])
        folder.hover()
        XCTAssertTrue(wait(for: folder) { $0.isHittable }, "sem ferramenta, a pasta volta a receber o ponteiro")
        folder.click()
        let back = app.buttons["Voltar"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "sem ferramenta, o clique abre a pasta")
        back.click()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
    }

    // MARK: Ligações entre cartões

    /// Com a ferramenta Ligar Cartões (tecla C), arrastar de um cartão a outro cria a ligação, que aparece para a leitura de tela
    /// com os títulos dos dois cartões no nome; ⌘Z a tira.
    @MainActor
    func testConnectToolLinksTwoCardsAndUndoes() throws {
        let app = launch()
        let today = app.buttons["Today"].firstMatch
        let alpha = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "o rascunho de exemplo tem o cartão Today")
        XCTAssertTrue(alpha.waitForExistence(timeout: 5), "e o cartão Alpha")
        let connector = app.buttons.matching(identifier: "board-connector").firstMatch
        XCTAssertFalse(connector.exists, "o rascunho de exemplo começa sem ligações")

        app.typeKey("c", modifierFlags: [])
        let start = today.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = alpha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.1, thenDragTo: end, withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)

        XCTAssertTrue(connector.waitForExistence(timeout: 5), "soltar sobre Alpha liga os dois cartões")
        XCTAssertTrue(
            connector.label.contains("Today") && connector.label.contains("Alpha"),
            "o nome da ligação diz os dois cartões: \(connector.label)")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(connector.waitForNonExistence(timeout: 5), "⌘Z tira a ligação")
    }

    /// Ligar de A para B e depois de B para A cria duas ligações (uma por sentido), cada uma com o seu nome para a leitura de tela;
    /// ⌘Z tira a de volta e deixa a de ida.
    @MainActor
    func testConnectToolLinksBothDirections() throws {
        let app = launch()
        let today = app.buttons["Today"].firstMatch
        let alpha = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10), "o rascunho de exemplo tem o cartão Today")
        XCTAssertTrue(alpha.waitForExistence(timeout: 5), "e o cartão Alpha")
        let connectors = app.buttons.matching(identifier: "board-connector")

        app.typeKey("c", modifierFlags: [])
        let todayPoint = today.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let alphaPoint = alpha.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        todayPoint.click(forDuration: 0.1, thenDragTo: alphaPoint, withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)
        XCTAssertTrue(connectors.firstMatch.waitForExistence(timeout: 5), "a ligação de ida entra")
        // A ferramenta volta ao ponteiro depois de ligar: a volta pede Ligar Cartões de novo.
        app.typeKey("c", modifierFlags: [])
        alphaPoint.click(forDuration: 0.1, thenDragTo: todayPoint, withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)

        let predicate = NSPredicate(format: "count == 2")
        expectation(for: predicate, evaluatedWith: connectors)
        waitForExpectations(timeout: 5)
        let labels = connectors.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.count, 2, "as duas direções existem juntas: \(labels)")
        XCTAssertEqual(Set(labels).count, 2, "cada ligação tem o seu nome: \(labels)")

        // A janela (não a tela) com as duas setas paralelas, para conferir a olho que as pontas encostam na borda dos cartões.
        attach(app, "ligacoes-dois-sentidos")

        app.typeKey("z", modifierFlags: .command)
        let single = NSPredicate(format: "count == 1")
        expectation(for: single, evaluatedWith: connectors)
        waitForExpectations(timeout: 5)
    }

    // MARK: Formas nas alças

    /// Confere que o valor do mural continua o mesmo por um instante: a forma solta fica nas alças, fora do mural, e só entra
    /// nele ao ser concluída.
    @MainActor
    private func expectStrokesStay(
        _ expected: String, in app: XCUIApplication, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let canvas = board(app)
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (canvas.value as? String ?? "") != expected }, object: nil)
        changed.isInverted = true
        XCTAssertEqual(
            XCTWaiter.wait(for: [changed], timeout: 1), .completed,
            "\(message): esperado \(expected), veio \(String(describing: canvas.value))", file: file, line: line)
    }

    /// O retângulo solto fica nas alças, fora do mural; arrastar um canto o ajusta; Return o grava. ⌘Z e ⇧⌘Z o tiram e o
    /// devolvem; com outra forma ainda nas alças, ⌘Z a conclui e a tira, e ⇧⌘Z a devolve.
    @MainActor
    func testRectangleWaitsInHandlesUntilReturn() throws {
        let app = launch()
        expectStrokes(Self.noStrokes, in: app, "o mural de exemplo não tem tinta")
        app.typeKey("r", modifierFlags: [])
        let start = emptySpot(app)
        let size = CGVector(dx: 150, dy: -80)
        stroke(from: start, by: size)
        expectStrokesStay(Self.noStrokes, in: app, "o retângulo solto fica nas alças, fora do mural")
        let hint = element("ink-status-hint", in: app)
        XCTAssertTrue(wait(for: hint) { $0.label.contains("Return conclui") }, "o aviso diz como concluir: \(hint.label)")

        // O canto onde o arrasto terminou é uma alça: arrastá-lo aumenta o retângulo, que continua nas alças.
        stroke(from: start.withOffset(size), by: CGVector(dx: 40, dy: -30))
        expectStrokesStay(Self.noStrokes, in: app, "ajustar o canto não grava")

        app.typeKey(.return, modifierFlags: [])
        expectStrokes("1 traço", in: app, "Return grava o retângulo")
        app.typeKey("z", modifierFlags: .command)
        expectStrokes(Self.noStrokes, in: app, "⌘Z tira o retângulo")
        app.typeKey("z", modifierFlags: [.command, .shift])
        expectStrokes("1 traço", in: app, "⇧⌘Z devolve o retângulo")

        // Return concluiu a forma e a ferramenta voltou ao ponteiro: o retângulo seguinte pede a ferramenta de novo.
        app.typeKey("r", modifierFlags: [])
        // Outro retângulo nas alças, à esquerda do primeiro e acima da barra de criar: ⌘Z o conclui e o tira, e o primeiro fica.
        stroke(from: start.withOffset(CGVector(dx: -260, dy: 0)), by: CGVector(dx: 120, dy: -60))
        expectStrokesStay("1 traço", in: app, "o segundo retângulo fica nas alças")
        app.typeKey("z", modifierFlags: .command)
        expectStrokesStay("1 traço", in: app, "⌘Z tira o retângulo das alças, não o gravado")
        app.typeKey("z", modifierFlags: [.command, .shift])
        expectStrokes("2 traços", in: app, "⇧⌘Z devolve o retângulo que estava nas alças")
    }

    /// A curva solta tem duas alças sobre ela; puxar uma faz um arco. Esc conclui a curva e a ferramenta volta ao ponteiro.
    @MainActor
    func testCurveEscapeConcludesThenLeaves() throws {
        let app = launchWithSidebar()
        openDrawMode(in: app)
        let curve = element("ink-shape-curve", in: app)
        curve.click()
        XCTAssertTrue(wait(for: curve) { $0.isSelected }, "a curva liga pelo painel")

        let start = spot(app, 0.62, 0.78)
        stroke(from: start, by: CGVector(dx: 210, dy: 0))
        expectStrokesStay(Self.noStrokes, in: app, "a curva solta fica nas alças")
        // A alça a ⅓ do caminho, puxada para cima: um arco.
        stroke(from: start.withOffset(CGVector(dx: 70, dy: 0)), by: CGVector(dx: 0, dy: -70))
        expectStrokesStay(Self.noStrokes, in: app, "curvar não grava")

        app.typeKey(.escape, modifierFlags: [])
        expectStrokes("1 traço", in: app, "Esc grava a curva")
        expectTool("ink-tool-none", in: app, "concluir a curva desliga a ferramenta")
        expectStrokes("1 traço", in: app, "a curva continua no mural")
    }

    /// Com a curva nas alças, Return a continua a partir da ponta: um trecho novo, reto, na direção dela e do tamanho dela, com a
    /// ponta nova à mão, sem gravar nada. Esc conclui a curva de dois trechos num traço só; ⌘Z a tira inteira e ⇧⌘Z a devolve.
    @MainActor
    func testCurveReturnContinuesFromTheEnd() throws {
        let app = launch()
        expectStrokes(Self.noStrokes, in: app, "o mural de exemplo não tem tinta")
        app.typeKey("b", modifierFlags: [])
        let start = emptySpot(app)
        stroke(from: start, by: CGVector(dx: 150, dy: 0))
        expectStrokesStay(Self.noStrokes, in: app, "a curva solta fica nas alças")
        let hint = element("ink-status-hint", in: app)
        XCTAssertTrue(
            wait(for: hint) { $0.label.contains("Return continua") && !$0.label.contains("Esc sai") },
            "o aviso diz que Return continua, sem o Esc sai genérico: \(hint.label)")

        app.typeKey(.return, modifierFlags: [])
        expectStrokesStay(Self.noStrokes, in: app, "Return continua a curva, sem gravá-la")
        // A ponta nova fica 150 pt adiante e é uma alça: arrastá-la não grava nada (um arrasto fora das alças concluiria a curva).
        stroke(from: start.withOffset(CGVector(dx: 300, dy: 0)), by: CGVector(dx: 0, dy: -60))
        expectStrokesStay(Self.noStrokes, in: app, "arrastar a ponta nova ajusta a curva")
        attach(app, "curva-continuada")

        app.typeKey(.escape, modifierFlags: [])
        expectStrokes("1 traço", in: app, "Esc grava a curva de dois trechos como um traço só")
        app.typeKey("z", modifierFlags: .command)
        expectStrokes(Self.noStrokes, in: app, "⌘Z tira a curva inteira")
        app.typeKey("z", modifierFlags: [.command, .shift])
        expectStrokes("1 traço", in: app, "⇧⌘Z devolve a curva inteira")
    }

    // MARK: Teclas das ferramentas x campos de texto

    /// Abre o rascunho de exemplo e deixa a barra lateral aberta no modo Murais, com a busca; o painel de desenho, que mostra qual
    /// ferramenta está ligada, fica no modo Desenhar (`openDrawMode`).
    @MainActor
    private func launchWithSidebar() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho deveria abrir no mural")
        app.assertDefaultWindowSize()
        return app
    }

    /// Troca o modo da barra lateral ("Murais" ou "Desenhar"). O painel de desenho só existe no Desenhar e a busca só nos outros;
    /// a ferramenta é da janela e continua ligada ao voltar. O segmento é achado pelo rótulo, porque os segmentos de um `Picker`
    /// segmentado saem com o nome do símbolo como identificador.
    @MainActor
    private func openSidebarMode(_ name: String, in app: XCUIApplication) {
        let label = NSPredicate(format: "label == %@", name)
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "o seletor da barra lateral tem o segmento \(name)")
        segment.click()
    }

    @MainActor
    private func openDrawMode(in app: XCUIApplication) {
        openSidebarMode("Desenhar", in: app)
        XCTAssertTrue(element("ink-panel", in: app).waitForExistence(timeout: 5), "a aba Desenhar mostra o painel")
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// Espera uma condição sobre o elemento, sem pausa fixa.
    @MainActor
    private func wait(
        for element: XCUIElement, timeout: TimeInterval = 5, _ predicate: @escaping (XCUIElement) -> Bool
    ) -> Bool {
        let condition = NSPredicate { _, _ in predicate(element) }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)], timeout: timeout) == .completed
    }

    /// Confere no painel que só a ferramenta pedida está escolhida.
    @MainActor
    private func expectTool(
        _ identifier: String, in app: XCUIApplication, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let expected = element(identifier, in: app)
        XCTAssertTrue(wait(for: expected) { $0.isSelected }, "\(message): \(identifier) escolhido", file: file, line: line)
        for other in ["ink-tool-none", "ink-tool-pen", "ink-tool-marker", "ink-tool-highlighter", "ink-tool-eraser"]
        where other != identifier {
            XCTAssertFalse(element(other, in: app).isSelected, "\(message): \(other) não", file: file, line: line)
        }
    }

    /// P, M, H e E (ferramentas), L, S, R, O e B (formas) e C (ligar cartões) digitados num campo de texto chegam ao campo e não
    /// ligam ferramenta nenhuma: na busca da barra lateral e na folha de legenda de um cartão.
    @MainActor
    func testToolKeysTypeIntoTextFields() throws {
        let app = launchWithSidebar()
        openDrawMode(in: app)
        expectTool("ink-tool-none", in: app, "o mural abre sem ferramenta")
        openSidebarMode("Murais", in: app)

        let search = element("sidebar-search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText("pmhelsrob")
        XCTAssertTrue(wait(for: search) { $0.value as? String == "pmhelsrob" }, "a busca recebe as letras: \(search.value ?? "")")
        // O C (ligar cartões) à parte: a digitação simulada deste Mac perde o "c" minúsculo nos campos de texto, também na versão
        // sem essa ferramenta (conferido em 04/11), então só se confere que a tecla não liga a ferramenta.
        search.typeText("c")
        search.typeKey("a", modifierFlags: .command)
        search.typeKey(.delete, modifierFlags: [])
        openDrawMode(in: app)
        XCTAssertFalse(element("ink-shape-connect", in: app).isSelected, "digitar C na busca não liga a ferramenta de ligar cartões")
        expectTool("ink-tool-none", in: app, "digitar na busca não liga ferramenta")

        let card = app.buttons["Running list of stuff"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.rightClick()
        app.menuItems["Adicionar legenda…"].firstMatch.click()
        let caption = app.textFields["Legenda"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5), "adicionar legenda abre a folha")
        caption.click()
        caption.typeText("pmhelsrob")
        XCTAssertTrue(wait(for: caption) { $0.value as? String == "pmhelsrob" }, "a legenda recebe as letras: \(caption.value ?? "")")
        caption.typeText("c")
        app.buttons["Cancelar"].firstMatch.click()
        XCTAssertTrue(caption.waitForNonExistence(timeout: 5))
        expectTool("ink-tool-none", in: app, "digitar na legenda não liga ferramenta")
        XCTAssertFalse(element("ink-shape-connect", in: app).isSelected, "digitar C na legenda não liga a ferramenta de ligar cartões")
    }

    /// Com uma ferramenta ligada, as letras digitadas na busca não trocam a ferramenta, e o painel de cores do sistema abre e
    /// fecha (⌘W) sem mudar a cor nem desligá-la.
    @MainActor
    func testToolStaysWhileTypingAndSystemColorPanelCloses() throws {
        let app = launchWithSidebar()
        openDrawMode(in: app)
        element("ink-tool-pen", in: app).click()
        expectTool("ink-tool-pen", in: app, "o lápis liga pelo painel")

        // A busca fica nos outros modos da barra lateral: a ferramenta é da janela e continua ligada quando se volta a ela.
        openSidebarMode("Murais", in: app)
        let search = element("sidebar-search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText("mhe")
        XCTAssertTrue(wait(for: search) { $0.value as? String == "mhe" }, "a busca recebe as letras: \(search.value ?? "")")
        search.typeKey("a", modifierFlags: .command)
        search.typeKey(.delete, modifierFlags: [])
        openDrawMode(in: app)
        expectTool("ink-tool-pen", in: app, "digitar na busca não troca a ferramenta")

        // "Outras Cores…" abre o painel de cores do sistema (uma janela à parte); fechá-lo não muda a cor nem a ferramenta.
        let before = InkColorProbe.selectedColorIdentifier(in: app)
        element("ink-color-other", in: app).click()
        let colorPanel = app.windows.matching(NSPredicate(format: "title IN %@", ["Cores", "Colors"])).firstMatch
        XCTAssertTrue(colorPanel.waitForExistence(timeout: 5), "Outras Cores… abre o painel de cores do sistema")
        // O painel de cores abre na frente sem virar a janela-chave (como no TextEdit): um ⌘W iria para a janela do mural e
        // fecharia a aba. Fecha-se pelo botão de fechar do próprio painel.
        colorPanel.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(colorPanel.waitForNonExistence(timeout: 5), "o botão de fechar fecha o painel de cores")
        XCTAssertEqual(InkColorProbe.selectedColorIdentifier(in: app), before, "fechar sem mexer não muda a cor")
        expectTool("ink-tool-pen", in: app, "o painel de cores não desliga a ferramenta")
    }

    /// Capturas na aparência escura: a tinta "Preto" sai clara, como o texto, e o marca-texto clareia o cartão em vez de
    /// escurecê-lo; o painel com as bolinhas de cor.
    @MainActor
    func testDarkAppearanceCaptures() throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-AppleInterfaceStyle", "Dark", "-uiTesting",
        ]
        app.launchInPortuguese()
        app.activate()
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10))
        draftEntry.click()
        let sticky = app.buttons["The idea is this"].firstMatch
        XCTAssertTrue(sticky.waitForExistence(timeout: 10))
        openDrawMode(in: app)

        element("ink-color-000000", in: app).click()
        element("ink-tool-marker", in: app).click()
        let start = spot(app, 0.7, 0.8)
        stroke(from: start, by: CGVector(dx: 160, dy: -20))
        element("ink-color-ffd60a", in: app).click()
        element("ink-tool-highlighter", in: app).click()
        let over = sticky.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.45))
        stroke(from: over, by: CGVector(dx: sticky.frame.width * 0.8, dy: 0))
        expectStrokes("2 traços", in: app, "o preto e o marca-texto")
        element("ink-tool-none", in: app).click()
        spot(app, 0.5, 0.97).hover()
        attach(app, "escuro-tinta-preta-marca-texto")
        let panel = XCTAttachment(screenshot: element("ink-panel", in: app).screenshot())
        panel.name = "escuro-painel"
        panel.lifetime = .keepAlways
        add(panel)
    }

    /// Capturas para conferir o desenho: três cores e o marca-texto sobre um cartão; o apagador no meio de um traço.
    @MainActor
    func testDrawingCaptures() throws {
        let app = launch()
        let sticky = app.buttons["The idea is this"].firstMatch
        XCTAssertTrue(sticky.waitForExistence(timeout: 10))
        let start = emptySpot(app)

        for (index, color) in ["Vermelho", "Azul", "Verde"].enumerated() {
            chooseColor(color, in: app)
            app.typeKey(index == 1 ? "m" : "p", modifierFlags: [])
            stroke(from: start.withOffset(CGVector(dx: 0, dy: CGFloat(index) * 36)), by: CGVector(dx: 220, dy: 18))
        }
        chooseColor("Amarelo", in: app)
        app.typeKey("h", modifierFlags: [])
        let over = sticky.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.45))
        stroke(from: over, by: CGVector(dx: sticky.frame.width * 0.8, dy: 0))
        expectStrokes("4 traços", in: app, "três cores e o marca-texto")
        app.typeKey(.escape, modifierFlags: [])
        spot(app, 0.5, 0.97).hover()
        attach(app, "desenho-cores")

        // O apagador parado no meio de um traço: o botão segura enquanto a captura é feita.
        app.typeKey("e", modifierFlags: [])
        let middle = start.withOffset(CGVector(dx: 110, dy: 9))
        middle.hover()
        // O círculo do apagador acompanha o ponteiro no quadro seguinte: um instante antes da captura.
        let settled = expectation(description: "o círculo do apagador aparece")
        settled.isInverted = true
        wait(for: [settled], timeout: 0.3)
        attach(app, "apagador")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    private func chooseColor(_ name: String, in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems["Desenhar"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        let colors = menu.menuItems["Cor"].firstMatch
        XCTAssertTrue(colors.waitForExistence(timeout: 5), "o menu Desenhar tem o submenu Cor")
        colors.hover()
        let item = colors.menuItems[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "a cor \(name) deveria estar no submenu")
        item.click()
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Descobre qual bolinha de cor do painel está marcada.
private enum InkColorProbe {
    @MainActor
    static func selectedColorIdentifier(in app: XCUIApplication) -> String? {
        let dots = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'ink-color-' AND identifier != 'ink-color-other'"))
        return dots.allElementsBoundByIndex.first { $0.isSelected }?.identifier
    }
}
