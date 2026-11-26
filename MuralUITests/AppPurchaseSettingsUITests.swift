import XCTest

final class AppPurchaseSettingsUITests: XCTestCase {
    /// Abre os Ajustes na aba Geral com a biblioteca de teste; `extra` acrescenta argumentos de lançamento.
    @MainActor
    private func launchSettings(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-settingsTab", "general", "-uiTesting"] + extra
        addTeardownBlock { @MainActor in app.terminate() }
        app.launch()
        app.typeKey(",", modifierFlags: .command)
        return app
    }

    /// Compra sem problema (estado inicial dos testes): a seção "App Store" não aparece.
    @MainActor
    func testPurchaseSectionIsHiddenWhenNothingNeedsAttention() throws {
        continueAfterFailure = false
        let app = launchSettings()
        // Um controle da mesma aba prova que os Ajustes abriram antes de afirmar a ausência da seção.
        XCTAssertTrue(app.descendants(matching: .any)["settings-visual-effects"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["settings-app-purchase-refresh"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["settings-app-purchase-status"].firstMatch.exists)
    }

    /// Compra não validada: a seção aparece com o estado e o botão de verificar.
    @MainActor
    func testPurchaseSectionShowsStatusAndExplicitVerification() throws {
        continueAfterFailure = false
        let app = launchSettings(extra: ["-uiTestingPurchaseUnverified"])

        let refresh = app.buttons["settings-app-purchase-refresh"].firstMatch
        let status = app.staticTexts["settings-app-purchase-status"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let settings = app.windows.containing(.button, identifier: "settings-app-purchase-refresh").firstMatch
        for _ in 0..<80 where !refresh.isHittable {
            app.typeKey(.tab, modifierFlags: [])
        }
        XCTAssertTrue(refresh.isHittable, "a seção App Store precisa ficar visível com a navegação por teclado do macOS")
        XCTAssertTrue(settings.frame.contains(refresh.frame))
        XCTAssertEqual(status.label.isEmpty ? status.value as? String : status.label, "Não foi possível validar a compra desta instalação.")
        XCTAssertEqual(refresh.label, "Verificar Compra na App Store…")
        XCTAssertTrue(refresh.isEnabled)
        let attachment = XCTAttachment(screenshot: settings.screenshot())
        attachment.name = "compra-ajustes-geral"
        attachment.lifetime = .keepAlways
        add(attachment)

        try app.performAccessibilityAudit(for: [.sufficientElementDescription]) { issue in
            guard let element = issue.element else { return false }
            return !element.identifier.hasPrefix("settings-app-purchase-")
        }
    }
}
