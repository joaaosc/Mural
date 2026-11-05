import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Barra de criação: apps da Apple")
@MainActor
struct CreationBarTests {
    @Test("Os apps seguem a ordem Notas, Atalhos, Gravador, Mapas, Calendário, Tempo")
    func order() {
        #expect(AppleApp.allCases.map(\.rawValue) == ["notes", "shortcuts", "voiceMemos", "maps", "calendar", "weather"])
        #expect(AppleApp.allCases.map(\.fallbackName) == ["Notas", "Atalhos", "Gravador", "Mapas", "Calendário", "Tempo"])
    }

    @Test("Só o Gravador não gera cartão de link")
    func linkApps() {
        #expect(AppleApp.allCases.filter { $0.appLinkApp == nil } == [.voiceMemos])
        #expect(AppleApp.maps.appLinkApp == .maps)
    }

    @Test("O nome localizado vem do catálogo e perde a extensão .app")
    func localizedName() {
        let catalog = AppleAppCatalog(
            locate: { URL(fileURLWithPath: "/Applications/\($0.rawValue).app") }, nameAtURL: { _ in "Notas Falsas.app" })
        #expect(catalog.displayName(for: .notes) == "Notas Falsas")
        #expect(catalog.isInstalled(.notes))
    }

    @Test("App ausente: nome de reserva, sem ícone e não instalado")
    func missingApp() {
        let catalog = AppleAppCatalog(locate: { _ in nil }, nameAtURL: { _ in "x" })
        #expect(!catalog.isInstalled(.weather))
        #expect(catalog.displayName(for: .weather) == "Tempo")
        #expect(catalog.icon(for: .weather) == nil)
    }
}
