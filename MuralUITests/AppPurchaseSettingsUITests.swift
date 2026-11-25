import XCTest

final class AppPurchaseSettingsUITests: XCTestCase {
    @MainActor
    func testPurchaseSectionShowsStatusAndExplicitVerification() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-settingsTab", "general", "-uiTesting"]
        app.launch()
        defer { app.terminate() }
        app.typeKey(",", modifierFlags: .command)

        let refresh = app.buttons["settings-app-purchase-refresh"].firstMatch
        let status = app.staticTexts["settings-app-purchase-status"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "A compra ainda não foi verificada.")
        XCTAssertEqual(refresh.label, "Verificar Compra na App Store…")
        XCTAssertTrue(refresh.isEnabled)

        for _ in 0..<80 where !refresh.isHittable {
            app.typeKey(.tab, modifierFlags: [])
        }
        XCTAssertTrue(refresh.isHittable)
        let settings = app.windows.containing(.button, identifier: "settings-app-purchase-refresh").firstMatch
        XCTAssertTrue(settings.frame.contains(refresh.frame))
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
