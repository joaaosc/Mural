import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Os textos puros do popover de informações do mural.
@Suite("Informações do mural: textos")
@MainActor
struct BoardInfoViewTests {
    @Test("O popover criado pela barra permite bloquear novamente o conteúdo da web")
    func toolbarPopoverOffersWebBlocking() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Mural importado", items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Mural importado"))
        await tab.session.load()
        let consent = RemoteContentConsent(directory: env.directory)
        consent.block(id)
        consent.allow(id)
        #expect(consent.canBlock(id))

        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 1_200, height: 700),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MuralWindowView(tabs: env.tabs).environment(consent))
        window.orderBack(nil)
        defer {
            env.tabs.windowToolbar?.closePopover()
            window.toolbar = nil
            window.orderOut(nil)
            window.contentView = nil
        }
        await waitUntil("a barra montar", timeout: .seconds(5)) { env.tabs.windowToolbar != nil }
        let bar = try #require(env.tabs.windowToolbar)
        bar.toolbar.autosavesConfiguration = false
        let host = NSHostingView(rootView: bar.infoContent(for: tab.session))
        let popoverWindow = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 300, height: 500),
            styleMask: [.borderless], backing: .buffered, defer: false)
        popoverWindow.isReleasedWhenClosed = false
        popoverWindow.setAccessibilityIdentifier("board-info-consent-test")
        popoverWindow.contentView = host
        popoverWindow.orderBack(nil)
        defer {
            popoverWindow.orderOut(nil)
            popoverWindow.contentView = nil
        }
        var texts: [String] = []
        let deadline = ContinuousClock.now + .seconds(5)
        repeat {
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
            _ = ToolbarMenuAccessibilityTests.actionNames(window: "board-info-consent-test", ids: ["board-info-popover"])
            texts = accessibilityTexts(in: host)
        } while !texts.contains("Bloquear conteúdo da web") && ContinuousClock.now < deadline
        #expect(texts.contains("Neste Mac"), "o conteúdo de Informações precisa estar montado")
        #expect(texts.contains("Bloquear conteúdo da web"))
        bar.closePopover()
        await env.finish()
    }

    private func accessibilityTexts(in node: Any, depth: Int = 0) -> [String] {
        guard depth < 30, let object = node as? NSObject else { return [] }
        var texts: [String] = []
        for getter in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"] {
            let selector = NSSelectorFromString(getter)
            if object.responds(to: selector), let value = object.perform(selector)?.takeUnretainedValue() as? String {
                texts.append(value)
            }
        }
        let selector = NSSelectorFromString("accessibilityChildren")
        if object.responds(to: selector), let children = object.perform(selector)?.takeUnretainedValue() as? [Any] {
            texts += children.flatMap { accessibilityTexts(in: $0, depth: depth + 1) }
        }
        return texts
    }

    private func cloud(_ database: BoardCloudInfo.Database, owner: String? = nil) -> BoardCloudInfo {
        BoardCloudInfo(
            database: database, zoneName: "zona", zoneOwnerName: "dono", ownerDisplayName: owner,
            permission: database == .private ? .owner : .readWrite)
    }

    @Test("Onde o mural está: neste Mac, iCloud privado, compartilhado por você ou por outra pessoa")
    func locationText() {
        #expect(BoardInfoView.location(of: nil, syncRole: nil) == "Neste Mac")
        // Sincronização desligada: mesmo com `cloud` no manifesto, o mural vale como local.
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: nil) == "Neste Mac")
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: .private) == "iCloud (privado)")
        #expect(BoardInfoView.location(of: cloud(.private), syncRole: .private, hasParticipants: true) == "Compartilhado por você")
        #expect(BoardInfoView.location(of: cloud(.shared, owner: "Ana"), syncRole: .shared) == "Compartilhado por Ana")
        #expect(BoardInfoView.location(of: cloud(.shared), syncRole: .shared) == "Compartilhado por outra pessoa")
    }

    @Test("A linha de totais fala de itens, pastas e textos livres")
    func itemsLineText() {
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0) == "0 itens")
        #expect(BoardInfoView.itemsLine(items: 1, folders: 0) == "1 item")
        #expect(BoardInfoView.itemsLine(items: 7, folders: 2) == "7 itens em 2 pastas")
        #expect(BoardInfoView.itemsLine(items: 3, folders: 1) == "3 itens em 1 pasta")
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0, freeTexts: 3) == "3 textos livres")
        #expect(BoardInfoView.itemsLine(items: 0, folders: 0, freeTexts: 1) == "1 texto livre")
        #expect(BoardInfoView.itemsLine(items: 2, folders: 0, freeTexts: 1) == "2 itens e 1 texto livre")
    }

    @Test("O tamanho em disco diz Indisponível quando a pasta não pôde ser lida")
    func diskSizeText() {
        #expect(BoardInfoView.DiskSize.calculating.text == "Calculando…")
        #expect(BoardInfoView.DiskSize.unavailable.text == "Indisponível")
    }
}
