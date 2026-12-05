import AppKit
import XCTest

/// Diagramas no app de verdade: inserir pelo editor da barra lateral, redimensionar pela alça do canto, marcar com um clique e
/// apagar com ⌫, e copiar como Mermaid pelo menu do diagrama.
final class DiagramUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre o rascunho de exemplo pela barra lateral e a deixa aberta: é nela que fica o editor de diagramas.
    @MainActor
    private func launch(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + extraArguments
        app.launchInPortuguese()
        app.activate()
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho deveria abrir no mural")
        app.assertDefaultWindowSize()
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func wait(for element: XCUIElement, _ predicate: @escaping (XCUIElement) -> Bool, timeout: TimeInterval = 5) -> Bool {
        let condition = NSPredicate { _, _ in predicate(element) }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)], timeout: timeout) == .completed
    }

    /// Os diagramas do mural têm o id "diagram-<UUID>"; os controles do editor, "diagram-editor-…".
    @MainActor
    private func boardDiagrams(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES %@", "diagram-[0-9A-F-]{36}"))
    }

    /// Abre a aba Diagramas da barra lateral (o segmento é achado pelo rótulo) e cria um retângulo e um losango: duas caixas de
    /// 160 × 80 lado a lado, a 40 pt uma da outra, 360 × 80 no mural. O losango, o último criado, fica selecionado no editor.
    @MainActor
    private func prepareTwoNodes(in app: XCUIApplication) {
        let label = NSPredicate(format: "label == %@", "Diagramas")
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "o seletor da barra lateral tem o segmento Diagramas")
        segment.click()
        let rectangle = element("diagram-editor-add-rectangle", in: app)
        XCTAssertTrue(rectangle.waitForExistence(timeout: 5), "a aba Diagramas mostra o editor")
        rectangle.click()
        element("diagram-editor-add-diamond", in: app).click()
        XCTAssertTrue(element("diagram-editor-node-text", in: app).waitForExistence(timeout: 5), "o nó novo fica selecionado")
    }

    /// Põe o diagrama do editor no mural, que não tem outro, e devolve o do mural.
    @MainActor
    private func insertDiagram(in app: XCUIApplication) -> XCUIElement {
        let diagrams = boardDiagrams(in: app)
        XCTAssertEqual(diagrams.count, 0, "o mural de exemplo não tem diagramas")
        element("diagram-editor-insert", in: app).click()
        let diagram = diagrams.firstMatch
        XCTAssertTrue(diagram.waitForExistence(timeout: 5), "Inserir no Mural põe o diagrama no mural")
        return diagram
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Arrastar a alça do canto por meia diagonal aumenta o quadro em 1,5 nas duas direções (um fator só, como numa imagem), e o
    /// tamanho ao soltar é o do último quadro: nada pula depois.
    @MainActor
    func testCornerHandleScalesTheDiagramWithThePointer() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        attach(app, "editor-na-barra-lateral-com-no-selecionado")
        let diagram = insertDiagram(in: app)
        let before = diagram.frame
        // A alça é um círculo de ~27 pt no canto do conteúdo (360 × 80 no mural); a largura na tela dá o zoom.
        let zoom = before.width / 360
        let handle = diagram.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: before.width - 12 * zoom, dy: before.height - 12 * zoom))
        handle.click(
            forDuration: 0.1, thenDragTo: handle.withOffset(CGVector(dx: before.width / 2, dy: before.height / 2)),
            withVelocity: XCUIGestureVelocity(300), thenHoldForDuration: 0.1)
        let grown = diagram.frame
        XCTAssertEqual(grown.width, before.width * 1.5, accuracy: 4, "meia diagonal aumenta a largura em 1,5: \(before) → \(grown)")
        XCTAssertEqual(grown.height, before.height * 1.5, accuracy: 4, "e a altura na mesma proporção: \(before) → \(grown)")
        XCTAssertEqual(grown.minX, before.minX, accuracy: 1, "o canto de cima à esquerda fica no lugar")
        XCTAssertEqual(grown.minY, before.minY, accuracy: 1)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in diagram.frame != grown }, object: nil)
        changed.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 1), .completed, "o quadro não muda depois de soltar: \(diagram.frame)")
    }

    /// Um clique marca o diagrama e ⌫ o apaga. Com o diagrama marcado, ⌘-clique num cartão tira a marcação dele: ⌫ apaga só o
    /// cartão (com a confirmação de sempre) e o diagrama fica.
    @MainActor
    func testClickMarksTheDiagramAndDeleteRemovesOnlyTheLastMarked() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        var diagram = insertDiagram(in: app)
        diagram.click()
        XCTAssertTrue(wait(for: diagram) { $0.label.hasPrefix("Diagrama marcado") }, "o clique marca o diagrama: \(diagram.label)")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(diagram.waitForNonExistence(timeout: 5), "⌫ apaga o diagrama marcado")

        diagram = insertDiagram(in: app)
        // A barra lateral fechada deixa o mural inteiro ao alcance do clique.
        app.buttons["murals-sidebar-button"].firstMatch.click()
        diagram.click()
        XCTAssertTrue(wait(for: diagram) { $0.label.hasPrefix("Diagrama marcado") }, "o clique marca o diagrama: \(diagram.label)")
        let card = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o rascunho de exemplo tem o cartão Alpha")
        XCUIElement.perform(withKeyModifiers: .command) {
            card.click()
        }
        XCTAssertTrue(wait(for: card) { $0.isSelected }, "⌘-clique marca o cartão")
        XCTAssertTrue(wait(for: diagram) { !$0.label.hasPrefix("Diagrama marcado") }, "e tira a marcação do diagrama: \(diagram.label)")
        app.typeKey(.delete, modifierFlags: [])
        let confirm = app.buttons["Apagar"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "apagar o cartão pede confirmação")
        confirm.click()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "⌫ apaga o cartão marcado")
        XCTAssertTrue(diagram.exists, "o diagrama continua no mural")
    }

    /// Com o diagrama marcado, clicar no campo Texto do editor leva o teclado à barra lateral; clicar de novo no MESMO diagrama o
    /// devolve ao mural: ⌫ apaga o diagrama, e não uma letra do texto do nó.
    @MainActor
    func testMarkingTheSameDiagramAgainBringsTheKeyboardBack() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        let diagram = insertDiagram(in: app)
        diagram.click()
        XCTAssertTrue(wait(for: diagram) { $0.label.hasPrefix("Diagrama marcado") }, "o clique marca o diagrama: \(diagram.label)")
        let text = element("diagram-editor-node-text", in: app)
        text.click()
        // Prova de que o campo ficou com o teclado: a letra digitada entra nele, e ⌫ a tira.
        app.typeKey("x", modifierFlags: [])
        XCTAssertTrue(wait(for: text) { $0.value as? String == "Losangox" }, "o campo Texto recebe o teclado: \(text.value ?? "")")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(wait(for: text) { $0.value as? String == "Losango" })
        diagram.click()
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(diagram.waitForNonExistence(timeout: 5), "⌫ apaga o diagrama marcado de novo")
        XCTAssertEqual(text.value as? String, "Losango", "o texto do nó no editor fica como estava")
    }

    /// Botão direito no diagrama → Copiar como Mermaid: a área de transferência recebe o texto, que começa por "flowchart".
    @MainActor
    func testCopyAsMermaidFromTheDiagramMenu() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        let diagram = insertDiagram(in: app)
        NSPasteboard.general.clearContents()
        diagram.rightClick()
        let copy = app.menuItems["Copiar como Mermaid"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "o menu do diagrama tem Copiar como Mermaid")
        copy.click()
        let copied = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in NSPasteboard.general.string(forType: .string)?.hasPrefix("flowchart") == true },
            object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [copied], timeout: 5), .completed,
            "a área de transferência tem o texto Mermaid: \(NSPasteboard.general.string(forType: .string) ?? "nada")")
    }

    /// Com a folha de editar aberta, o diagrama some do mural (outro Mac): Salvar fica apagado e "Inserir como Novo Diagrama" traz
    /// a edição de volta como um diagrama novo.
    @MainActor
    func testInsertAsNewDiagramAfterTheEditedDiagramVanishes() throws {
        let app = launch(extraArguments: ["-uiTestingRemoveEditedDiagram"])
        prepareTwoNodes(in: app)
        let diagram = insertDiagram(in: app)
        diagram.rightClick()
        let edit = app.menuItems["Editar Diagrama"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "o menu do diagrama tem Editar Diagrama")
        edit.click()

        XCTAssertTrue(element("diagram-editor-missing", in: app).waitForExistence(timeout: 10), "o aviso aparece quando o diagrama some")
        XCTAssertFalse(element("diagram-editor-save", in: app).isEnabled, "sem o diagrama, Salvar fica apagado")
        let insert = element("diagram-editor-insert-as-new", in: app)
        XCTAssertTrue(insert.waitForExistence(timeout: 5))
        insert.click()
        XCTAssertTrue(boardDiagrams(in: app).firstMatch.waitForExistence(timeout: 5), "o diagrama novo entra no mural")
        attach(app, "diagrama-inserido-como-novo")
    }

    /// Nó novo ganha o foco no campo Texto com o nome todo marcado (digitar substitui); depois de ligar os dois e arrastar um,
    /// a conexão continua entre eles e o nó marcado é o arrastado.
    @MainActor
    func testNewNodeFocusesTheTextAndDraggingKeepsTheConnection() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        let text = element("diagram-editor-node-text", in: app)
        // O foco é pedido depois de a animação assentar (~350 ms); digitar só vale com ele no campo.
        XCTAssertTrue(wait(for: text) { ($0.debugDescription).contains("Keyboard Focused") }, "o campo Texto ganha o foco ao criar")
        // ⌘A no campo com foco deixa o texto marcado sem depender de a seleção automática (50 ms depois do foco) já ter chegado.
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("z", modifierFlags: [])
        XCTAssertTrue(wait(for: text) { $0.value as? String == "z" }, "o nome padrão estava marcado: \(text.value ?? "")")
        // O losango (n2) está selecionado: liga-o ao retângulo.
        // O Menu do SwiftUI aparece como botão de menu ou de pop-up conforme o SDK: acha-se por qualquer tipo, pelo id.
        let connect = element("diagram-editor-connect", in: app)
        XCTAssertTrue(connect.waitForExistence(timeout: 5), "o Ligar a… existe")
        app.activate()
        // Por coordenada: o clique do elemento espera o aviso de "menu aberto" que o Menu do SwiftUI não manda ao teste.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: connect.frame.midX - window.frame.minX, dy: connect.frame.midY - window.frame.minY)).click()
        let target = app.menuItems["Retângulo"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "o menu Ligar a… lista o retângulo")
        // Pelo teclado: o quadro que o XCUITest dá ao item do menu aberto por coordenada cai fora dele e o clique o fecha.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        let edge = app.staticTexts["z → Retângulo"].firstMatch
        XCTAssertTrue(edge.waitForExistence(timeout: 5), "a conexão aparece na lista")
        let rectangle = element("diagram-editor-node-n1", in: app)
        let diamond = element("diagram-editor-node-n2", in: app)
        // O retângulo está fora da área visível da prévia (ela rolou até o losango): basta ele existir com o rótulo certo.
        XCTAssertTrue(wait(for: rectangle) { $0.label.contains("Retângulo") })
        let start = diamond.frame
        let center = diamond.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.click(
            forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 40)),
            withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.1)
        XCTAssertTrue(
            wait(for: diamond) { abs($0.frame.minY - (start.minY + 40)) < 6 }, "o nó andou com o ponteiro: \(start) → \(diamond.frame)")
        XCTAssertTrue(wait(for: diamond) { $0.isSelected }, "arrastar seleciona o nó")
        XCTAssertTrue(edge.exists, "a conexão continua entre os dois")
        attach(app, "editor-depois-do-arrasto")
    }

    /// ⌫ com a prévia do editor em foco apaga o nó selecionado (e só ele); com o campo de texto em edição, apaga letras.
    @MainActor
    func testDeleteKeyRemovesTheSelectedNodeOfThePreview() throws {
        let app = launch()
        prepareTwoNodes(in: app)
        let rectangle = element("diagram-editor-node-n1", in: app)
        let diamond = element("diagram-editor-node-n2", in: app)
        // O losango, recém-criado, é o que a prévia rolou para mostrar (o retângulo fica fora da área visível). Por coordenada.
        diamond.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertTrue(wait(for: diamond) { $0.isSelected }, "o clique seleciona o losango")
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(wait(for: diamond) { !$0.exists }, "⌫ apaga o nó selecionado")
        XCTAssertTrue(rectangle.exists, "o outro nó continua")
        attach(app, "editor-depois-do-delete")
    }
}
