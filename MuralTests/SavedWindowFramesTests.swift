import AppKit
import Foundation
import Testing

@testable import Mural

/// No modo de teste, o quadro de janela guardado nas preferências não vale, mas também não é apagado.
@Suite("Quadros de janela guardados no modo de teste")
@MainActor
struct SavedWindowFramesTests {
    @Test("A janela ignora o quadro guardado e o valor guardado continua lá")
    func ignoresSavedFrameWithoutErasingIt() throws {
        let defaults = UserDefaults.standard
        let name = "teste-\(UUID().uuidString)"
        let key = "NSWindow Frame \(name)"
        let saved = "100 100 400 300 0 0 1680 1050 "
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.set(saved, forKey: key)
        defer {
            defaults.removeObject(forKey: key)
            defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain)
        }

        // Controle positivo: o quadro guardado vale numa janela nova.
        let control = makeWindow()
        #expect(control.setFrameUsingName(name), "o quadro guardado devia valer antes da chamada")

        LaunchConfiguration.ignoreSavedWindowFrames()

        let window = makeWindow()
        let original = window.frame
        #expect(!window.setFrameUsingName(name), "depois da chamada o quadro guardado não vale")
        #expect(window.frame == original)

        let persistent = try #require(defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? ""))
        #expect(persistent[key] as? String == saved)
    }

    private func makeWindow() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
    }
}
