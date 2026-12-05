import XCTest

/// Auditoria automática de acessibilidade do sistema nas telas principais. Só anexa os achados (um anexo por tela): a lista
/// decide o que vira defeito. O teste só falha se a auditoria não conseguir rodar.
final class AccessibilityAuditUITests: XCTestCase {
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
        app.assertDefaultWindowSize()
        return app
    }

    /// O tipo do achado por extenso (o `rawValue` é só um número de bits).
    private static func name(of type: XCUIAccessibilityAuditType) -> String {
        let names: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "elementDetection"), (.hitRegion, "hitRegion"),
            (.sufficientElementDescription, "sufficientElementDescription"), (.action, "action"), (.parentChild, "parentChild"),
        ]
        let found = names.filter { type.contains($0.0) }.map(\.1)
        return found.isEmpty ? "tipo \(type.rawValue)" : found.joined(separator: "+")
    }

    @MainActor
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        var found: [String] = []
        try app.performAccessibilityAudit(for: .all) { issue in
            // O tipo e o quadro (linha `Attributes:` da descrição de depuração) acham no código o elemento sem id nem rótulo.
            let attributes =
                issue.element?.debugDescription.split(separator: "\n").first { $0.contains("Attributes:") }
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            found.append(
                "\(Self.name(of: issue.auditType))\t\(issue.element?.identifier ?? "")\t\(issue.element?.label ?? "")\t\(issue.compactDescription)\t\(attributes)"
            )
            return true  // registra sem falhar: a lista de achados decide o que vira correção
        }
        let attachment = XCTAttachment(string: found.isEmpty ? "nenhum achado" : found.joined(separator: "\n"))
        attachment.name = "auditoria-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testAuditMainScreens() throws {
        let app = launch()

        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 20), "sem abas, a galeria ocupa a janela")
        try audit(app, "galeria")

        app.buttons["new-board-button"].firstMatch.click()
        XCTAssertTrue(app.textFields["Nome do mural"].firstMatch.waitForExistence(timeout: 5), "a folha de novo mural abre")
        try audit(app, "novo-mural")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.textFields["Nome do mural"].firstMatch.waitForNonExistence(timeout: 5), "Esc fecha a folha")

        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "a barra lateral oferece o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho abre no mural")
        try audit(app, "mural")

        app.typeKey(",", modifierFlags: .command)
        let opened = NSPredicate { _, _ in app.windows.count >= 2 }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: opened, object: nil)], timeout: 10)
        XCTAssertGreaterThanOrEqual(app.windows.count, 2, "os Ajustes abrem numa janela própria")
        try audit(app, "ajustes")
    }
}
