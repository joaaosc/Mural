import XCTest

final class AppPurchaseSettingsUITests: XCTestCase {
    @MainActor
    func testPurchaseSectionShowsStatusAndExplicitVerification() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-settingsTab", "general", "-uiTesting"]
        addTeardownBlock { @MainActor in app.terminate() }
        app.launch()
        app.typeKey(",", modifierFlags: .command)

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
        XCTAssertEqual(status.label.isEmpty ? status.value as? String : status.label, "A compra ainda não foi verificada.")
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
