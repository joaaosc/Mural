import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

/// O Compartilhar do iCloud na barra da janela. Item escondido não é revalidado pelo sistema: quem o escondeu tem de trazê-lo de
/// volta, e a barra só sabe que a aba ganhou um mural salvo se observar isso.
@Suite("Compartilhar na barra: some e volta com o mural salvo", .serialized)
@MainActor
struct WindowToolbarShareItemTests {
    @Test("Sem sincronização, o convite não aparece na barra nem na paleta de personalização")
    func localLibraryOmitsInvitations() throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        #expect(!bar.toolbarDefaultItemIdentifiers(bar.toolbar).contains(.iCloudShare))
        #expect(!bar.toolbarAllowedItemIdentifiers(bar.toolbar).contains(.iCloudShare))
        #expect(bar.toolbarDefaultItemIdentifiers(bar.toolbar).contains(.export))
    }

    #if DEBUG
    @Test("Escondido sem mural salvo, o Compartilhar volta quando a aba passa a ter um e some quando ela fecha")
    func shareItemFollowsTheSelectedBoard() async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        // A configuração gravada da pessoa trocaria os itens da barra: o teste parte do conjunto padrão e não grava nada.
        bar.toolbar.autosavesConfiguration = false
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .closable], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        bar.install(in: window)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.toolbar = nil
        }
        let item = try #require(
            bar.toolbar.items.first { $0.itemIdentifier == .iCloudShare }, "o Compartilhar faz parte do conjunto padrão da barra")
        let validated = try #require(item as? ValidatedToolbarItem)

        // Como o sistema faz com um item à mostra: revalida, e sem mural salvo ele se esconde.
        validated.validate()
        #expect(item.isHidden, "sem aba não há o que compartilhar")

        // Escondido, o item não passa mais por `validate()` (aqui não o chamamos, como o sistema): só a barra pode trazê-lo de volta.
        let id = try await env.seed(items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        await waitUntil("o Compartilhar voltar com um mural salvo na aba", timeout: .seconds(3)) { !item.isHidden }

        env.tabs.close(tab.id)
        await waitUntil("o Compartilhar sumir quando a aba fecha", timeout: .seconds(3)) { item.isHidden }
        await env.finish()
    }

    @Test("Item novo na barra (personalizar, paleta) já nasce com a regra: escondido sem mural salvo, à mostra com ele")
    func newlyAddedShareItemGetsTheRule() async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        func addedItem() throws -> NSToolbarItem {
            let item = try #require(bar.toolbar(bar.toolbar, itemForItemIdentifier: .iCloudShare, willBeInsertedIntoToolbar: true))
            bar.toolbarWillAddItem(
                Notification(name: NSToolbar.willAddItemNotification, object: bar.toolbar, userInfo: ["item": item]))
            return item
        }
        #expect(try addedItem().isHidden, "sem aba não há o que compartilhar")

        let id = try await env.seed(items: [])
        _ = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        #expect(try !addedItem().isHidden, "com um mural salvo na aba o botão aparece")
        await env.finish()
    }
    #endif

    @Test("Itens do » (Minimapa, grade e lista) levam a marca de ligado e o habilitado do botão")
    func overflowMenuItemsMirrorTheButtons() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        func menuItem(_ id: NSToolbarItem.Identifier) throws -> NSMenuItem {
            let item = try #require(bar.toolbar(bar.toolbar, itemForItemIdentifier: id, willBeInsertedIntoToolbar: true))
            return try #require(item.menuFormRepresentation)
        }
        let minimap = try menuItem(.minimap)
        let grid = try menuItem(.galleryGrid)
        // Sem mural à frente a galeria está à mostra: grade e lista valem, o minimapa não.
        #expect(!bar.validateMenuItem(minimap))
        #expect(bar.validateMenuItem(grid))
        let shown = AppearancePreferences.appDefaults.object(forKey: MinimapPreference.storageKey) as? Bool ?? true
        #expect(minimap.state == (shown ? .on : .off))
        let id = try await env.seed(items: [])
        _ = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        #expect(bar.validateMenuItem(minimap))
        #expect(!bar.validateMenuItem(grid))
        await env.finish()
    }
}
