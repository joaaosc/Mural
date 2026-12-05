import AppKit
import XCTest

/// O menu de contexto do cartão abre com os itens de sempre, na ordem de sempre, por todo caminho: com o ponteiro em cima, num
/// cartão que chegou ao ponteiro parado (sem o ponteiro entrar nele) e num cartão marcado e movido pelo teclado.
final class CardContextMenuUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Os itens de uma nota solta no mural, na ordem do menu (as cores e os separadores ficam de fora).
    private static let noteItems = [
        "Abrir", "Renomear…", "Adicionar legenda…", "Adicionar etiquetas…", "Salvar no Notas", "Mover para a pasta", "Apagar…",
    ]

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        let card = app.buttons["The Cottage"].firstMatch
        if !card.waitForExistence(timeout: 2) {
            let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
            draftEntry.click()
            XCTAssertTrue(card.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
            let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
            XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5))
            sidebarButton.click()
            XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
        }
        app.assertDefaultWindowSize()
        return app
    }

    /// O item do menu aberto. Os menus da barra têm itens de mesmo nome que, fechados, ficam com quadro vazio: só o do menu
    /// aberto pode ser clicado, então a busca espera por um que possa.
    @MainActor
    private func shownMenuItem(_ title: String, in app: XCUIApplication) -> XCUIElement? {
        let query = app.menuItems.matching(NSPredicate(format: "title == %@", title))
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if let shown = query.allElementsBoundByIndex.first(where: { $0.isHittable }) { return shown }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return nil
    }

    /// Confere os itens de sempre, um abaixo do outro na ordem, e fecha o menu.
    @MainActor
    private func assertNoteMenu(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        var lastY = -CGFloat.infinity
        for title in Self.noteItems {
            guard let item = shownMenuItem(title, in: app) else {
                XCTFail("o menu do cartão deveria ter \(title)", file: file, line: line)
                return
            }
            XCTAssertGreaterThan(item.frame.minY, lastY, "\(title) fora da ordem de sempre", file: file, line: line)
            lastY = item.frame.minY
        }
        app.typeKey(.escape, modifierFlags: [])
        let closed = NSPredicate { _, _ in self.shownMenuItemNow("Apagar…", in: app) == nil }
        wait(for: [XCTNSPredicateExpectation(predicate: closed, object: nil)], timeout: 5)
    }

    @MainActor
    private func shownMenuItemNow(_ title: String, in app: XCUIApplication) -> XCUIElement? {
        app.menuItems.matching(NSPredicate(format: "title == %@", title)).allElementsBoundByIndex.first { $0.isHittable }
    }

    /// O quadro do elemento depois que ele para de andar (a rolagem e o movimento animam).
    @MainActor
    private func settledFrame(_ element: XCUIElement) -> CGRect {
        var last = element.frame
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let now = element.frame
            if now == last { return now }
            last = now
        }
        return last
    }

    /// Ponto da janela em coordenadas de tela (as de `frame`), preso à janela e não a um cartão.
    @MainActor
    private func point(in window: XCUIElement, at target: CGPoint) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: target.x - window.frame.minX, dy: target.y - window.frame.minY))
    }

    @MainActor
    func testMenuOnCardUnderPointer() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.hover()
        card.rightClick()
        assertNoteMenu(in: app)
    }

    /// O cartão chega ao ponteiro parado: o mural muda debaixo dele (zoom pelo teclado, ⌘=), sem nenhum movimento do ponteiro que
    /// anuncie o cartão antes do clique direito, que sai no mesmo ponto. É o caso do cartão que rola para baixo do ponteiro; a
    /// roda e as setas simuladas pelo teste não chegaram a mover o mural (gravações de 11/11), o zoom pelo atalho sim.
    @MainActor
    func testMenuOnCardThatMovedUnderStillPointer() throws {
        // "Alpha", e não "Design Philosophy": na janela de teste esta fica cortada na borda esquerda, e o ponto que ela passava a
        // cobrir caía fora da janela (o clique direito ia para outro app). Primeira abertura: onde o cartão fica depois de um passo de zoom, para achar um ponto que ele passa a cobrir. O zoom de
        // volta não devolve o mural ao mesmo lugar (medido: 120 pt de diferença), então a medida é feita numa abertura e o teste
        // numa segunda, que começa igual.
        var app = launch()
        var card = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let before = settledFrame(card)
        app.typeKey("=", modifierFlags: .command)
        let zoomed = settledFrame(card)
        let candidates = [
            CGPoint(x: before.midX, y: (before.maxY + zoomed.maxY) / 2),
            CGPoint(x: (before.maxX + zoomed.maxX) / 2, y: before.midY),
            CGPoint(x: before.midX, y: (before.minY + zoomed.minY) / 2),
            CGPoint(x: (before.minX + zoomed.minX) / 2, y: before.midY),
        ]

        app = launch()
        let window = app.windows.firstMatch
        card = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        // A segunda abertura começa no mesmo lugar, a menos de um ou dois pontos (medido): a medida da primeira é corrigida por eles.
        let again = settledFrame(card)
        let shift = CGSize(width: again.minX - before.minX, height: again.minY - before.minY)
        XCTAssertLessThan(abs(shift.width) + abs(shift.height), 8, "a segunda abertura começa igual: \(before) → \(again)")
        let expected = zoomed.offsetBy(dx: shift.width, dy: shift.height)
        let buttons = app.buttons.allElementsBoundByIndex.map(\.frame)
        let target = try XCTUnwrap(
            candidates.map { CGPoint(x: $0.x + shift.width, y: $0.y + shift.height) }.first { point in
                expected.insetBy(dx: 6, dy: 6).contains(point) && !again.insetBy(dx: -6, dy: -6).contains(point)
                    && window.frame.insetBy(dx: 20, dy: 60).contains(point)
                    && !buttons.contains { $0.contains(point) }
            },
            "nenhum ponto vazio que o cartão passe a cobrir: antes \(again), depois do zoom \(expected)")

        let pointer = point(in: window, at: target)
        pointer.hover()
        app.typeKey("=", modifierFlags: .command)
        let moved = settledFrame(card)
        XCTAssertTrue(moved.contains(target), "o cartão deveria ter chegado ao ponteiro: \(moved), ponteiro \(target)")

        pointer.rightClick()
        assertNoteMenu(in: app)
    }

    /// ⌘A marca os cartões pelo teclado e a seta os move: o menu continua o de sempre no cartão marcado e movido.
    @MainActor
    func testMenuOnCardSelectedAndMovedByKeyboard() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let before = settledFrame(card)

        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.rightArrow, modifierFlags: [])
        let moved = NSPredicate { _, _ in card.frame.minX > before.minX + 1 }
        wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 5)
        XCTAssertGreaterThan(card.frame.minX, before.minX + 1, "a seta deveria mover o cartão marcado pelo ⌘A")

        card.rightClick()
        assertNoteMenu(in: app)
    }

    // MARK: Exportar nota

    /// Abre o menu da nota e o submenu "Exportar", e devolve o item pedido dele.
    @MainActor
    private func exportItem(_ title: String, in app: XCUIApplication, on card: XCUIElement) -> XCUIElement? {
        card.hover()
        card.rightClick()
        guard let submenu = shownMenuItem("Exportar", in: app) else { return nil }
        submenu.click()
        return shownMenuItem(title, in: app)
    }

    /// O menu de uma nota tem "Exportar" com os dois itens.
    @MainActor
    func testNoteMenuHasExportSubmenu() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertNotNil(exportItem("Markdown…", in: app, on: card), "o submenu Exportar deveria ter Markdown…")
        XCTAssertNotNil(shownMenuItem("Copiar como Markdown", in: app), "o submenu Exportar deveria ter Copiar como Markdown")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    /// "Copiar como Markdown" põe na área de transferência o texto da nota, com o título e sem a sintaxe interna do Buvard.
    @MainActor
    func testCopyAsMarkdownPutsPlainTextOnThePasteboard() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        // O teste troca a área de transferência de quem o roda: o texto que estava lá volta no fim.
        let previous = NSPasteboard.general.string(forType: .string)
        addTeardownBlock {
            NSPasteboard.general.clearContents()
            if let previous { NSPasteboard.general.setString(previous, forType: .string) }
        }
        NSPasteboard.general.clearContents()
        let item = try XCTUnwrap(exportItem("Copiar como Markdown", in: app, on: card))
        item.click()
        let copied = NSPredicate { _, _ in NSPasteboard.general.string(forType: .string) != nil }
        wait(for: [XCTNSPredicateExpectation(predicate: copied, object: nil)], timeout: 10)
        let text = try XCTUnwrap(NSPasteboard.general.string(forType: .string), "a área de transferência deveria ter texto")
        XCTAssertTrue(text.contains("Design Philosophy"), "o texto deveria ter o título da nota")
        XCTAssertFalse(text.contains("mural-card:"), "nada interno do Buvard no texto")
        XCTAssertTrue(text.hasSuffix("\n"), "o texto termina com quebra de linha")
    }

    /// "Markdown…" abre o painel de salvar com o nome da nota; Esc o cancela.
    @MainActor
    func testExportMarkdownOpensTheSavePanelWithTheNoteName() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let item = try XCTUnwrap(exportItem("Markdown…", in: app, on: card))
        item.click()
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 30), "o painel de salvar a nota deveria abrir")
        let name = panel.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(
            (name.value as? String ?? "").contains("Design Philosophy"), "o nome sugerido deveria ser o da nota: \(name.value ?? "")")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "Esc cancela o painel")
    }

    /// O submenu Exportar tem "PDF…", e ele abre o painel de salvar com o nome da nota; Esc o cancela.
    @MainActor
    func testExportPDFOpensTheSavePanelWithTheNoteName() throws {
        let app = launch()
        let card = app.buttons["Design Philosophy"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let item = try XCTUnwrap(exportItem("PDF…", in: app, on: card), "o submenu Exportar deveria ter PDF…")
        item.click()
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 30), "o painel de salvar o PDF deveria abrir")
        let name = panel.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue((name.value as? String ?? "").contains("Design Philosophy"), "nome sugerido: \(name.value ?? "")")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "Esc cancela o painel")
    }
}
