import AppKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Popover Apps…")
@MainActor
struct AppSourcesPopoverTests {
    @Test("A dica de cada app segue a ordem da lista")
    func hints() {
        #expect(
            AppleApp.creationSources.map(\.pickerHint) == [
                "Escolher um atalho", "Arrastar uma gravação", "Buscar um lugar", "Buscar um livro", "Escolher arquivos de contato",
                "Buscar uma cidade",
            ])
    }

    @Test("Os ids das linhas são create-app-<app>")
    func ids() {
        #expect(
            AppleApp.creationSources.map { "create-app-\($0.rawValue)" } == [
                "create-app-shortcuts", "create-app-voiceMemos", "create-app-maps", "create-app-books", "create-app-contacts",
                "create-app-weather",
            ])
    }

    @Test("Com o catálogo sem nenhum app, o popover monta e não instalado vira texto")
    func rendersWithoutApps() {
        let catalog = AppleAppCatalog(locate: { _ in nil }, nameAtURL: { _ in "x" })
        #expect(AppleApp.creationSources.allSatisfy { !catalog.isInstalled($0) })
        let host = NSHostingView(rootView: AppSourcesPopover(catalog: catalog, onSelect: { _ in }))
        #expect(host.fittingSize.width >= 280)
        #expect(host.fittingSize.height > 100)
    }

    @Test("Setas pulam linhas desabilitadas e não dão a volta")
    func keyboardNavigation() {
        let enabled = [false, true, false, true, true]
        let next = AppSourcesPopover.nextEnabledIndex
        #expect(next(nil, 1, enabled) == 1)
        #expect(next(nil, -1, enabled) == 4)
        #expect(next(1, 1, enabled) == 3)
        #expect(next(4, 1, enabled) == 4)
        #expect(next(3, -1, enabled) == 1)
        #expect(next(1, -1, enabled) == 1)
        #expect(next(nil, 1, [false, false]) == nil)
    }
}
