import AppKit
import ApplicationServices
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Os três menus da janela (Zoom e Compartilhar na barra, Destacar a cor na barra flutuante) têm de abrir pelo VoiceOver: cada
/// um precisa oferecer à acessibilidade a ação de apertar ou a de mostrar o menu. A medida é a árvore de acessibilidade do
/// próprio processo, a mesma que o VoiceOver lê, com um botão comum da barra como controle: sem a ação nele, a leitura não vale.
///
/// Ler a árvore liga a acessibilidade do SwiftUI no processo até o fim da rodada (ver `SidebarKeyboardReachTests`).
@Suite("Menus da janela abrem pela acessibilidade", .serialized)
@MainActor
struct ToolbarMenuAccessibilityTests {
    /// O botão comum da barra (controle) e os três menus.
    static let control = "murals-sidebar-button"
    static let menus = ["toolbar-zoom", "toolbar-share", "color-filter"]
    static let windowID = "toolbar-menus-accessibility-window"

    @Test("Zoom, Compartilhar e Destacar a cor oferecem apertar ou mostrar o menu, como um botão comum da barra")
    func menusOfferAnOpeningAction() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Aberto"))
        let session = tab.session
        await session.load()
        // O grupo de filtros pode estar desligado nos Ajustes de quem roda o teste; com uma cor escolhida ele aparece sempre.
        session.colorFilter = .green

        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        // A configuração gravada da pessoa trocaria os itens da barra: o teste parte do conjunto padrão e não grava nada.
        bar.toolbar.autosavesConfiguration = false
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_400, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier(Self.windowID)
        window.contentView = NSHostingView(rootView: RootView(session: session).environment(env.tabs))
        bar.install(in: window)
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.toolbar = nil
            window.contentView = nil
        }
        await waitUntil("o mural ficar pronto", timeout: .seconds(10)) {
            session.restorationPhase == .ready && session.zoom.isInteractive
        }
        for _ in 0..<10 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }

        // No ator principal: uma leitura da própria árvore é atendida na thread de quem pergunta, e o AppKit e o SwiftUI só montam
        // a acessibilidade na principal (numa thread de fundo o corpo das views era avaliado fora dela e o app caía).
        let ids = [Self.control] + Self.menus
        var measure = Self.actionNames(window: Self.windowID, ids: ids)
        // Com a máquina carregada a janela demora a entrar na árvore de acessibilidade (portão de 04/12: "nenhuma com o id do
        // teste"): lê de novo até achar todos, com prazo. O critério abaixo não muda.
        let deadline = ContinuousClock.now + .seconds(10)
        while measure.actions.count < ids.count, ContinuousClock.now < deadline {
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            measure = Self.actionNames(window: Self.windowID, ids: ids)
        }
        measure.status += ", Space ativo: \(window.isOnActiveSpace), app ativo: \(NSApp.isActive), visível: \(window.isVisible)"
        let report = ids.map {
            "\($0): \(measure.actions[$0].map { $0.joined(separator: ", ") } ?? "não achado") | \(measure.details[$0] ?? "")"
        }
        Attachment.record(([measure.status] + report).joined(separator: "\n"), named: "acoes-de-acessibilidade.txt")

        let control = measure.actions[Self.control] ?? []
        try #require(control.contains("AXPress"), "controle sem AXPress, a leitura não vale: \(measure.status); \(report)")
        for menu in Self.menus {
            let actions = measure.actions[menu] ?? []
            #expect(actions.contains("AXPress") || actions.contains("AXShowMenu"), "\(menu) sem ação de abrir: \(report)")
            // Além de abrir, o VoiceOver precisa de um nome para anunciar o menu.
            #expect(measure.details[menu]?.contains("AXTitle=-") == false, "\(menu) sem nome: \(report)")
        }
        await env.finish()
    }

    /// Os dois itens hospedados da barra (views do SwiftUI) não têm texto próprio: sem dica e sem uma forma em menu, o modo "só
    /// texto" da barra e o menu » (item que não cabe) não teriam o que mostrar. As cópias em menu seguem o mesmo estado do SwiftUI:
    /// sem mural na frente, nada age.
    @Test(
        "Zoom e Compartilhar ou exportar têm dica e uma forma em menu com o nome e os comandos",
        arguments: [
            ("zoom", "Zoom", ["Aproximar", "Afastar", "Tamanho Real", "Ajustar à Janela"]),
            ("export", "Compartilhar ou Exportar", ["Exportar como Imagem…", "Salvar uma Cópia…"]),
        ])
    func hostedItemsHaveTooltipAndMenuForm(identifier: String, title: String, commands: [String]) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "ToolbarMenuForm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: BoardLibrary(rootDirectory: directory)))
        let bar = WindowToolbar(tabs: tabs, undoState: UndoState())
        let item = try #require(
            bar.toolbar(bar.toolbar, itemForItemIdentifier: NSToolbarItem.Identifier(identifier), willBeInsertedIntoToolbar: false))

        #expect(item.toolTip?.isEmpty == false, "\(title): sem dica")
        let form = try #require(item.menuFormRepresentation, "\(title): sem forma em menu")
        #expect(form.title == title)
        let entries = (form.submenu?.items ?? []).filter { !$0.isSeparatorItem }
        for command in commands { #expect(entries.contains { $0.title == command }, "\(title): falta \(command)") }
        if identifier == "zoom" {
            // Os valores prontos saem escritos como o sistema escreve a porcentagem (o texto muda com o idioma).
            for preset in ZoomToolbarMenu.presets {
                #expect(entries.contains { $0.title == ZoomToolbarMenu.percentText(preset) }, "Zoom: falta \(preset) %")
            }
        }
        for entry in entries { #expect(!bar.validateMenuItem(entry), "\(entry.title) agiria sem mural na frente") }
    }

    struct Measure {
        var elements: [String: AXUIElement] = [:]
        var status: String
        var actions: [String: [String]]
        /// Papel, título, descrição e dica de cada elemento: só entram no anexo, não no critério.
        var details: [String: String] = [:]
    }

    /// As ações de acessibilidade dos elementos com os identificadores dados, dentro da janela marcada com `window`.
    static func actionNames(window windowID: String, ids: [String]) -> Measure {
        let app = AXUIElementCreateApplication(getpid())
        AXUIElementSetMessagingTimeout(app, 10)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
        guard error == .success, let windows = value as? [AXUIElement] else {
            return Measure(status: "janelas: erro \(error.rawValue)", actions: [:])
        }
        guard let window = windows.first(where: { identifier(of: $0) == windowID }) else {
            return Measure(status: "janelas: \(windows.count), nenhuma com o id do teste", actions: [:])
        }
        var elements: [String: AXUIElement] = [:]
        var actions: [String: [String]] = [:]
        var details: [String: String] = [:]
        var queue = [window]
        var visited = 0
        while !queue.isEmpty, visited < 5_000 {
            let element = queue.removeFirst()
            visited += 1
            if let id = identifier(of: element), ids.contains(id), actions[id] == nil {
                elements[id] = element
                var names: CFArray?
                let result = AXUIElementCopyActionNames(element, &names)
                actions[id] = result == .success ? (names as? [String] ?? []) : ["erro \(result.rawValue)"]
                details[id] = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
                    .map { "\($0)=\(string($0, of: element) ?? "-")" }.joined(separator: " ")
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
                let list = children as? [AXUIElement]
            {
                queue += list
            }
        }
        return Measure(
            elements: elements, status: "janelas: \(windows.count), elementos lidos: \(visited)", actions: actions, details: details)
    }

    private static func identifier(of element: AXUIElement) -> String? {
        string(kAXIdentifierAttribute, of: element)
    }

    private static func string(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
