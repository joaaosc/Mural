import XCTest

/// A galeria com a biblioteca cheia (200 murais, o teto de `-uiTestingBoards`): rola até o fim, o último mural existe e abre.
final class GalleryScaleUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Espera pela condição, sem tempo fixo.
    @MainActor
    private func wait(timeout: TimeInterval = 10, for condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// A galeria ordena do atualizado há menos tempo ao mais antigo: o "Mural 01", criado primeiro, é o último da lista.
    @MainActor
    func testScrollingTheGalleryOf200BoardsReachesTheLastOneAndOpensIt() throws {
        let app = XCUIApplication()
        app.terminate()
        // Os pares vêm antes de "-uiTesting": depois dele, o macOS os leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "200", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let gallery = app.descendants(matching: .any)["board-gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 20), "sem abas, a galeria ocupa a área principal")
        let count = app.descendants(matching: .any)["gallery-count"].firstMatch
        // O texto está no valor; além dos 200 criados pelo argumento, a biblioteca de teste tem o rascunho de exemplo.
        XCTAssertTrue(
            wait { count.exists && ((count.value as? String)?.hasPrefix("20") ?? false) },
            "a galeria conta os murais criados: \(count.debugDescription)")

        let last = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gallery-board-' AND label == 'Mural 01'")).firstMatch
        // As setas movem a seleção e a galeria rola até ela (o rolar por gesto não chega à galeria no XCUITest): ↓ até a última
        // linha e → até o último mural, que aparece quando o contêiner preguiçoso o cria.
        var attempts = 0
        while !(last.exists && last.isHittable), attempts < 120 {
            app.typeKey(attempts < 60 ? .downArrow : .rightArrow, modifierFlags: [])
            attempts += 1
        }
        XCTAssertTrue(last.exists, "o último mural da galeria existe depois de andar até o fim (\(attempts) setas)")
        XCTAssertTrue(last.isHittable, "e está à vista")
        last.click()
        XCTAssertTrue(
            app.buttons.matching(identifier: "board-tab").firstMatch.waitForExistence(timeout: 15), "clicar nele abre o mural numa aba")
    }

    /// Anexa a janela da galeria (200 murais) para a conferência visual; `-appAppearance dark` liga a aparência escura.
    @MainActor
    private func attachGalleryWindow(named name: String, appearance: [String]) throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "200"] + appearance + ["-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let count = app.descendants(matching: .any)["gallery-count"].firstMatch
        XCTAssertTrue(wait(timeout: 20) { count.exists && ((count.value as? String)?.hasPrefix("20") ?? false) })
        // As capas das células na tela chegam depois da galeria: espera a fila de desenho assentar.
        _ = XCTWaiter().wait(for: [XCTestExpectation(description: "capas")], timeout: 8)
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testAttachGalleryLight() throws { try attachGalleryWindow(named: "galeria-claro", appearance: []) }

    @MainActor
    func testAttachGalleryDark() throws {
        try attachGalleryWindow(named: "galeria-escuro", appearance: ["-appAppearance", "dark"])
    }
}
