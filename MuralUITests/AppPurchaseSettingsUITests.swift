import XCTest

final class AppPurchaseSettingsUITests: XCTestCase {
    /// Abre os Ajustes na aba Geral com a biblioteca de teste; `extra` acrescenta argumentos de lançamento.
    @MainActor
    private func launchSettings(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-settingsTab", "general", "-uiTesting"] + extra
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchInPortuguese()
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
        // A seção é a primeira da aba Geral: tem de estar à vista sem rolar nada.
        XCTAssertTrue(refresh.isHittable, "a seção App Store precisa abrir à vista, no alto dos Ajustes")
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

    /// Quem não apoia tem “Restaurar compras” à mão e não vê o selo. O teste não clica: no app de verdade o botão pede a senha
    /// da Conta Apple.
    @MainActor
    func testSupporterSectionOffersRestoreWithoutBadge() throws {
        continueAfterFailure = false
        let app = launchSettings()
        let restore = app.buttons["settings-supporter-restore"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 10))
        XCTAssertEqual(restore.label, "Restaurar compras")
        XCTAssertTrue(restore.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["settings-supporter-badge"].firstMatch.exists)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription]) { issue in
            guard let element = issue.element else { return false }
            return !element.identifier.hasPrefix("settings-supporter-")
        }

        // A seção fica no fim da aba Geral. Rola pelo teclado, como o teste do tema: a roda simulada não moveu este formulário.
        for _ in 0..<6 where !restore.isHittable { app.typeKey(.pageDown, modifierFlags: []) }
        XCTAssertTrue(restore.isHittable, "a seção do apoio precisa ficar à vista ao rolar os Ajustes")
        let settings = app.windows.containing(.button, identifier: "settings-supporter-restore").firstMatch
        let attachment = XCTAttachment(screenshot: settings.screenshot())
        attachment.name = "apoio-ajustes-geral"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
