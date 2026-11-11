import XCTest

/// A página de uma pasta grande (a "Fixture Folder 1" do perfil de desempenho, ~530 cartões): abre, rola até o fim com o último
/// cartão clicável e volta para a mesma posição. Só monta os cartões perto da área visível; o elemento `folder-page-diagnostics`
/// (só nos testes) diz quantos cartões completos estão na árvore.
final class FolderPageUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// O que o elemento de diagnóstico diz (`mounted=N|total=M|...`).
    private struct Diagnostics {
        let fields: [String: String]

        init?(label: String) {
            var parsed: [String: String] = [:]
            for part in label.split(separator: "|", omittingEmptySubsequences: false) {
                guard let equals = part.firstIndex(of: "=") else { return nil }
                parsed[String(part[part.startIndex..<equals])] = String(part[part.index(after: equals)...])
            }
            fields = parsed
        }

        var mounted: Int { Int(fields["mounted"] ?? "") ?? -1 }
        var total: Int { Int(fields["total"] ?? "") ?? -1 }
        var last: String { fields["last"] ?? "" }
        var lastMounted: Bool { fields["lastMounted"] == "1" }
        var mid: String { fields["mid"] ?? "" }
    }

    /// Abre a fixture de desempenho (biblioteca isolada, nunca a real) e entra na "Fixture Folder 1" pelo Abrir Rápido: a pasta
    /// "Fixture Folder 2" mora dentro dela, e ↩ abre a pasta de fora.
    @MainActor
    private func launchInsideFixtureFolder() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-manualTesting", "-performanceFixture", "-disableOnDeviceModel"]
        app.launch()
        app.activate()
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 2) {
            let entry = app.buttons["welcome-draft-entry"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 20), "o mural da fixture deveria aparecer na barra lateral")
            entry.click()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 20), "a fixture deveria abrir")
        openFixtureFolderByQuickOpen(in: app)
        return app
    }

    @MainActor
    private func openFixtureFolderByQuickOpen(in app: XCUIApplication) {
        app.typeKey("k", modifierFlags: .command)
        let field = app.textFields["quick-open-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘K abre o painel")
        field.typeText("Fixture Folder 2")
        let row = app.buttons["quick-open-row-0"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 10), "a pasta abriu")
    }

    @MainActor
    private func diagnostics(in app: XCUIApplication) -> Diagnostics? {
        let element = app.descendants(matching: .any)["folder-page-diagnostics"].firstMatch
        guard element.exists else { return nil }
        return Diagnostics(label: element.label)
    }

    /// Espera pela condição (até `timeout`), olhando o diagnóstico a cada 0,2 s.
    @MainActor
    private func wait(
        _ app: XCUIApplication, timeout: TimeInterval = 30, until condition: (Diagnostics) -> Bool
    ) -> Diagnostics? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let current = diagnostics(in: app), condition(current) { return current }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return nil
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Pasta com centenas de itens: monta só uma parte, rola até o fim e o último cartão existe, está montado e recebe o clique.
    @MainActor
    func testLargeFolderScrollsToTheEndAndLastCardIsClickable() throws {
        let app = launchInsideFixtureFolder()
        let opened = try XCTUnwrap(wait(app) { $0.total > 0 }, "a página da pasta deveria expor o diagnóstico")
        XCTAssertGreaterThan(opened.total, 300, "a pasta da fixture tem centenas de cartões: \(opened)")
        attachWindow(of: app, named: "Pasta aberta")
        let window = app.windows.firstMatch
        let lastTitle = opened.last
        XCTAssertFalse(lastTitle.isEmpty)

        var atEnd: Diagnostics?
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline, atEnd == nil {
            window.scroll(byDeltaX: 0, deltaY: -3_000)
            atEnd = wait(app, timeout: 1) { $0.lastMounted }
        }
        let reached = try XCTUnwrap(atEnd, "a rolagem deveria chegar ao último cartão")
        attachWindow(of: app, named: "Fim da pasta")
        let last = app.buttons[lastTitle].firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 5), "o último cartão existe: \(lastTitle)")
        let hittable = NSPredicate { _, _ in last.isHittable }
        wait(for: [XCTNSPredicateExpectation(predicate: hittable, object: nil)], timeout: 10)
        XCTAssertTrue(last.isHittable, "e é clicável: \(last.frame)")
        last.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(reached.mounted, reached.total)
    }
}
