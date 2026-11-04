import XCTest

/// A barra da janela, montada em AppKit como a do Safari: a faixa de abas é elástica (ocupa o espaço livre e acompanha a
/// janela), a barra é uma faixa só sobre a janela inteira e os botões não mudam quando a barra lateral abre ou fecha.
final class WindowToolbarUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre a cópia de teste numa janela de `width` pt e abre o rascunho de exemplo, para haver uma aba.
    @MainActor
    private func launch(width: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par de preferência vem antes de `-uiTesting`, como nas outras classes.
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-uiTestingWindowWidth", "\(width)", "-uiTesting",
        ]
        app.launch()
        app.activate()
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

    /// Nas larguras 1240 e 1024: a faixa e os botões são os mesmos com a barra lateral aberta e fechada (a barra é uma faixa
    /// só sobre a janela), os controles ficam na mesma linha e nada vai ao menu de transbordo a 1240 pt. Na janela maior, a
    /// faixa é maior.
    @MainActor
    func testTabStripIsElasticAndButtonsDoNotDependOnTheSidebar() throws {
        var stripWidths: [Int: CGFloat] = [:]
        for width in [1240, 1024] {
            let app = launch(width: width)
            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, CGFloat(width), accuracy: 2, "a janela abre na largura pedida")

            let open = state(of: app)
            attach(app, open, "barra-\(width)-aberta")
            app.typeKey("s", modifierFlags: [.command, .control])
            let sidebarSearch = app.descendants(matching: .any)["sidebar-search"].firstMatch
            XCTAssertTrue(sidebarSearch.waitForNonExistence(timeout: 5), "⌃⌘S fecha a barra lateral")
            let closed = state(of: app)
            attach(app, closed, "barra-\(width)-fechada")

            XCTAssertEqual(
                Set(open.buttons.keys), Set(closed.buttons.keys),
                "os mesmos controles com a barra lateral aberta e fechada a \(width) pt")
            XCTAssertEqual(open.strip.width, closed.strip.width, accuracy: 2, "a faixa não depende da barra lateral")
            if width == 1240 {
                XCTAssertFalse(
                    app.toolbars.firstMatch.popUpButtons["more toolbar items"].isHittable,
                    "a 1240 pt nada fica no menu de transbordo")
            }
            // Os glifos ficam na mesma linha: todos os controles com o mesmo centro vertical.
            let centers = closed.buttons.values.map(\.midY) + [closed.strip.midY]
            if let top = centers.max(), let bottom = centers.min() {
                XCTAssertLessThanOrEqual(top - bottom, 1, "controles alinhados na vertical a \(width) pt")
            }
            stripWidths[width] = closed.strip.width
            app.terminate()
        }
        let wide = try XCTUnwrap(stripWidths[1240])
        let narrow = try XCTUnwrap(stripWidths[1024])
        XCTAssertGreaterThan(wide, narrow + 150, "a faixa acompanha a largura da janela")
    }
}
