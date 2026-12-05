import XCTest

/// Segura o app parado para que a memória seja lida DE FORA (`footprint`, `heap`, `malloc_history`, `vmmap`) e atribuída a
/// quem a guarda. Só roda com `TEST_RUNNER_MURAL_MEM=1`; com `TEST_RUNNER_MURAL_MEM_STACKS=1` o app grava a pilha de cada
/// alocação viva (`MallocStackLogging`), o que aumenta a memória dele: a medida do total sai de uma rodada sem pilhas.
final class MemoryHoldUITests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    @MainActor
    private func launch(_ arguments: [String]) throws -> XCUIApplication {
        try XCTSkipUnless(environment["MURAL_MEM"] == "1", "medição de memória: rode com TEST_RUNNER_MURAL_MEM=1")
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"] + arguments
        if environment["MURAL_MEM_STACKS"] == "1" {
            app.launchEnvironment["MallocStackLogging"] = "lite"
        }
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        return app
    }

    /// Espera `seconds`, ou menos se quem mede de fora já terminou e criou `/tmp/mural-memoria-solta`.
    private func hold(_ seconds: Int) {
        let release = "/tmp/mural-memoria-solta"
        for _ in 0..<seconds {
            if FileManager.default.fileExists(atPath: release) { break }
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "repouso")], timeout: 1)
        }
    }

    /// Mural de 2 000 cartões aberto e parado no zoom padrão; depois, no zoom mínimo (todos os cartões na janela).
    @MainActor
    func testHoldFixture() throws {
        let app = try launch(["-manualTesting", "-performanceFixture"])
        let folder = app.buttons["Fixture Folder 1"].firstMatch
        if !folder.waitForExistence(timeout: 5) {
            let entry = app.buttons["welcome-draft-entry"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 20), "o mural da fixture deveria aparecer na barra lateral")
            entry.click()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 30), "a fixture de 2.000 cartões deveria abrir")
        hold(Int(environment["MURAL_MEM_HOLD"] ?? "") ?? 90)
        guard environment["MURAL_MEM_ZOOM"] == "1" else { return }
        for _ in 0..<12 { app.typeKey("-", modifierFlags: .command) }
        hold(60)
    }

    /// App aberto sem mural: só a barra lateral e a galeria da biblioteca dos testes.
    @MainActor
    func testHoldEmptyLibrary() throws {
        let app = try launch(["-uiTesting"])
        XCTAssertTrue(app.descendants(matching: .any)["sidebar-search"].firstMatch.waitForExistence(timeout: 20))
        hold(Int(environment["MURAL_MEM_HOLD"] ?? "") ?? 90)
    }
}
