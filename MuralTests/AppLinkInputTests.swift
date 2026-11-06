import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Texto da folha de app")
@MainActor
struct AppLinkInputTests {
    @Test("Link do app certo fica pronto; de outro app avisa; texto solto em Notas é inválido")
    func classification() {
        #expect(AppLinkInput.evaluate("  ", for: .notes) == .empty)
        #expect(AppLinkInput.evaluate("applenotes://showNote?identifier=A", for: .notes).draft?.app == .notes)
        #expect(AppLinkInput.evaluate("shortcuts://run-shortcut?name=X", for: .notes) == .otherApp(.shortcuts))
        #expect(AppLinkInput.evaluate("https://example.com", for: .notes) == .invalid)
        #expect(AppLinkInput.evaluate("lista de compras", for: .notes) == .invalid)
    }

    @Test("Mapas e Tempo aceitam endereço e cidade escritos")
    func freeText() {
        let place = AppLinkInput.evaluate("Rua Augusta, 100", for: .maps).draft
        #expect(place?.app == .maps)
        #expect(place?.title == "Rua Augusta, 100")
        #expect(place?.place == nil)
        let city = AppLinkInput.evaluate("São Paulo", for: .weather).draft
        #expect(city?.app == .weather)
        #expect(city?.title == "São Paulo")
    }

    @Test("Texto com dois-pontos sem esquema conhecido vira busca no Mapas e no Tempo; endereço web não")
    func colonText() {
        #expect(AppLinkInput.evaluate("Paris:França", for: .maps).draft?.app == .maps)
        #expect(AppLinkInput.evaluate("Lisboa:PT", for: .weather).draft?.app == .weather)
        #expect(AppLinkInput.evaluate("https://example.com", for: .maps) == .invalid)
        #expect(AppLinkInput.evaluate("Paris:França", for: .notes) == .invalid)
    }

    @Test("Colar link lê a área de transferência indicada")
    func pasted() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("mural.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("shortcuts://open-shortcut?name=Foco", forType: .string)
        #expect(AppLinkInput.pasted(for: .shortcuts, from: pasteboard)?.title == "Foco")
        #expect(AppLinkInput.pasted(for: .notes, from: pasteboard) == nil)
        pasteboard.clearContents()
        #expect(AppLinkInput.pasted(for: .shortcuts, from: pasteboard) == nil)
    }
}
