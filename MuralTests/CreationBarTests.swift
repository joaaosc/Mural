import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Barra de criação: apps da Apple")
@MainActor
struct CreationBarTests {
    @Test("A criação oferece Atalhos, Gravador, Mapas, Livros, Contatos, Tempo (sem o Notas e o Calendário, que tem botão próprio)")
    func order() {
        #expect(AppleApp.creationSources.map(\.rawValue) == ["shortcuts", "voiceMemos", "maps", "books", "contacts", "weather"])
        #expect(AppleApp.creationSources.map(\.fallbackName) == ["Atalhos", "Gravador", "Mapas", "Livros", "Contatos", "Tempo"])
    }

    @Test("Só o Gravador e o Contatos não geram cartão de link")
    func linkApps() {
        #expect(AppleApp.allCases.filter { $0.appLinkApp == nil } == [.voiceMemos, .contacts])
        #expect(AppleApp.maps.appLinkApp == .maps)
    }

    @Test("O nome localizado vem do catálogo e perde a extensão .app")
    func localizedName() {
        let catalog = AppleAppCatalog(
            locate: { URL(fileURLWithPath: "/Applications/\($0.rawValue).app") }, nameAtURL: { _ in "Notas Falsas.app" })
        #expect(catalog.displayName(for: .notes) == "Notas Falsas")
        #expect(catalog.isInstalled(.notes))
    }

    @Test("App ausente: nome de reserva e não instalado")
    func missingApp() {
        let catalog = AppleAppCatalog(locate: { _ in nil }, nameAtURL: { _ in "x" })
        #expect(!catalog.isInstalled(.weather))
        #expect(catalog.displayName(for: .weather) == "Tempo")
    }

    @Test("Todo app tem um SF Symbol que existe no sistema")
    func symbolsExist() {
        for app in AppleApp.allCases {
            #expect(NSImage(systemSymbolName: app.symbol, accessibilityDescription: nil) != nil, "\(app.symbol)")
        }
        #expect(NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil) != nil)
        #expect(NSImage(systemSymbolName: "link.badge.plus", accessibilityDescription: nil) != nil)
    }
}
