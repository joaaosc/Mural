import AppKit
import Carbon.HIToolbox
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O Tab percorre a janela real (barra da janela, lista de murais, galeria) e passa pelos botões da lista.
///
/// A janela fica fora da tela e o app não é ativado: o Tab é dado dentro do processo, sem tomar o teclado de ninguém. Quem diz
/// onde está o foco é a acessibilidade do próprio app (o elemento focado, quando é uma linha da lista) e, quando ela fica parada
/// na janela, o quadro do proxy de foco do AppKit, que tem de cruzar o quadro de uma linha da lista.
@Suite("Tab na lista de murais")
@MainActor
struct SidebarKeyboardReachTests {
    /// Como o campo de busca recebeu o teclado: pelo Tab (navegação por teclado ligada) ou por um clique (desligada).
    enum Arrival: String, CaseIterable {
        case tab, click
    }

    @Test("Cada volta do Tab passa por pelo menos um botão da lista", .serialized, arguments: Arrival.allCases)
    func tabReachesTheSidebarList(arrival: Arrival) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralSidebarTab-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        _ = try await library.createNamedBoard("A")
        _ = try await library.createNamedBoard("B")
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        // Sem trocar a política de ativação do processo de teste.
        tabs.dockPresence = { _ in }
        let organization = LibraryOrganizationModel(directory: directory)
        await organization.load()
        tabs.organization = organization
        tabs.search = LibrarySearchModel(library: library)

        let window = OffscreenKeyWindow(
            contentRect: NSRect(x: -9_000, y: -9_000, width: 1_000, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MuralWindowView(tabs: tabs))
        window.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        window.orderBack(nil)
        window.makeKey()
        defer {
            window.orderOut(nil)
            // A barra da janela é revalidada por um temporizador depois do teste; sem ela a janela não deixa nada para validar.
            window.toolbar = nil
            window.contentView = nil
        }

        // A barra da janela só é instalada quando a janela vira a principal; a lista aparece depois de lida.
        try await waitUntil {
            window.toolbar != nil && tabs.sidebarLibrary.isLoaded && tabs.sidebarLibrary.entries.count >= 2
        }
        try await settle(window)

        // O estado da navegação por teclado é global: um clique zera o que o caso anterior deixou ligado.
        let click = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        KeyboardNavigation.shared.observe(click)

        switch arrival {
        case .tab:
            for _ in 0..<30 where !Self.isFieldEditor(window.firstResponder) {
                try pressTab(in: window)
                try await settle(window, frames: 2)
            }
        case .click:
            guard let field = Self.findField(in: window.contentView) else {
                Issue.record("o campo de busca não foi achado na janela")
                return
            }
            window.makeFirstResponder(field)
        }
        try await settle(window)
        #expect(Self.isFieldEditor(window.firstResponder), "o campo não recebeu o teclado (\(arrival.rawValue))")
        let before = Self.identifiers(in: window.contentView)
        #expect(before.contains { $0.hasPrefix("search-suggestion-type-") }, "sem sugestões (\(arrival.rawValue)): \(before)")
        #expect(before.contains { $0.hasPrefix("saved-board-entry-") }, "sem a lista (\(arrival.rawValue)): \(before)")

        // Um Tab sai do campo e cai na lista; o bloco de sugestões some com o foco.
        try pressTab(in: window)
        try await settle(window)
        #expect(!Self.isFieldEditor(window.firstResponder))
        let stop = Stop(window: window, rows: Self.listRowFrames(in: window.contentView))
        #expect(stop.isInSidebarList, "o Tab depois do campo não parou na lista: \(stop.description)")
        #expect(!Self.identifiers(in: window.contentView).contains { $0.hasPrefix("search-suggestion-") }, "o bloco não saiu")

        var path: [Stop] = []
        for _ in 0..<100 {
            path.append(Stop(window: window, rows: Self.listRowFrames(in: window.contentView)))
            try pressTab(in: window)
            try await settle(window, frames: 2)
        }
        // A primeira parada é o foco inicial da janela, que o ciclo não repete.
        let cycle = Array(path.dropFirst())
        let period = Self.period(of: cycle.map(\.description)) ?? cycle.count
        let lap = cycle.prefix(period)
        let listStops = lap.filter(\.isInSidebarList).count
        let trace = lap.map(\.description).joined(separator: "\n")
        #expect(listStops >= 1, "\(period) paradas por volta, \(listStops) na lista:\n\(trace)")
    }

    private static func isFieldEditor(_ responder: NSResponder?) -> Bool {
        (responder as? NSTextView)?.isFieldEditor == true
    }

    /// O campo de busca: a view com o id `sidebar-search` ou, na falta dela, o primeiro `NSTextField` editável.
    private static func findField(in view: NSView?) -> NSView? {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let views = view.map(all) ?? []
        return views.first { $0.accessibilityIdentifier() == "sidebar-search" }
            ?? views.first { ($0 as? NSTextField)?.isEditable == true }
    }

    /// Os ids de acessibilidade da árvore da janela, até 40 níveis (sem a barra de título, cujo elemento remoto trava a consulta).
    private static func identifiers(in root: NSObject?) -> [String] { elements(in: root).map(\.id) }

    /// Os quadros das linhas da lista de murais e dos cabeçalhos das seções, em coordenadas da janela (origem embaixo, como o
    /// AppKit). A acessibilidade dá o quadro em coordenadas de tela, que numa janela fora da tela não bate com `convertToScreen`:
    /// por isso se mede a partir do quadro de acessibilidade da própria `contentView`.
    private static func listRowFrames(in contentView: NSView?) -> [CGRect] {
        let origin = contentView?.accessibilityFrame().origin ?? .zero
        return elements(in: contentView).filter { element in listPrefixes.contains { element.id.hasPrefix($0) } }
            .map { $0.frame.offsetBy(dx: -origin.x, dy: -origin.y) }
    }

    fileprivate static let listPrefixes = ["saved-board-entry-", "sidebar-section-", "sidebar-folder-", "welcome-draft-entry"]

    private static func elements(in root: NSObject?) -> [(id: String, frame: CGRect)] {
        var result: [(id: String, frame: CGRect)] = []
        // Cada elemento é visitado uma vez: a árvore de acessibilidade tem ciclos e, sem isto, a busca não termina.
        var visited: Set<ObjectIdentifier> = []
        func walk(_ object: NSObject, depth: Int) {
            guard depth < 40, visited.insert(ObjectIdentifier(object)).inserted else { return }
            if let id = object.value(forKey: "accessibilityIdentifier") as? String, !id.isEmpty {
                result.append((id, (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero))
            }
            for child in (object.value(forKey: "accessibilityChildren") as? [Any]) ?? [] {
                if let child = child as? NSObject { walk(child, depth: depth + 1) }
            }
        }
        if let root { walk(root, depth: 0) }
        return result
    }

    /// Dá o Tab como o teclado daria: o monitor do app vê a tecla antes da janela (`KeyboardNavigation`), e o laço de teclas da
    /// janela anda. Com um campo de texto ativo quem tem o teclado é o editor de campo, e o Tab dele sai do campo.
    private func pressTab(in window: NSWindow) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                isARepeat: false, keyCode: UInt16(kVK_Tab)))
        KeyboardNavigation.shared.observe(event)
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
            editor.insertTab(nil)
        } else {
            window.selectNextKeyView(nil)
        }
    }

    /// O menor período com que a sequência se repete a partir do começo (ao menos duas voltas inteiras observadas).
    static func period(of sequence: [String]) -> Int? {
        guard sequence.count > 2 else { return nil }
        return (1...(sequence.count / 2)).first { candidate in
            (0..<(sequence.count - candidate)).allSatisfy { sequence[$0] == sequence[$0 + candidate] }
        }
    }

    /// Uma parada do Tab: quem tem o teclado no AppKit e o elemento que a acessibilidade dá como focado.
    @MainActor
    private struct Stop {
        let description: String
        let isInSidebarList: Bool

        private static func sameShape(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
        }

        init(window: NSWindow, rows: [CGRect]) {
            let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            let element = NSApp.accessibilityFocusedUIElement as? NSObject
            let kind = element.map { String(describing: type(of: $0)).prefix(40).description } ?? "nil"
            let frame = (element as? NSAccessibilityElementProtocol)?.accessibilityFrame() ?? .zero
            let identifier = (element?.value(forKey: "accessibilityIdentifier") as? String) ?? ""
            // O foco de acessibilidade pode ficar parado no elemento da janela (quando o campo recebeu o teclado por clique): o
            // proxy de foco do AppKit tem o quadro de verdade. Só conta como da lista se tem a posição horizontal e o tamanho de uma
            // linha dela (os botões do rodapé são menores). A posição vertical não entra: medida, ela diverge entre o proxy
            // e a acessibilidade (368 pt na janela de teste).
            let proxy = (window.firstResponder as? NSView).flatMap { $0.window == nil ? nil : $0.convert($0.bounds, to: nil) }
            let inSidebarColumn =
                responder == "KeyViewProxy" && (proxy.map { box in rows.contains { Self.sameShape($0, box) } } ?? false)
            let proxyText = proxy.map { "\($0)" } ?? "-"
            description = "\(responder) | \(kind)[\(identifier)] x=\(Int(frame.minX)) w=\(Int(frame.width)) proxy=\(proxyText)"
            // A acessibilidade dá como focado ou a rolagem da lista (largura da barra) ou o elemento da própria linha.
            isInSidebarList =
                inSidebarColumn || (kind.contains("ScrollView") && abs(frame.width - MuralsSidebar.width) < 1)
                || SidebarKeyboardReachTests.listPrefixes.contains { identifier.hasPrefix($0) }
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("a janela não ficou pronta a tempo")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Deixa a janela desenhar alguns quadros, para o foco do SwiftUI assentar.
    private func settle(_ window: NSWindow, frames: Int = 10) async throws {
        for _ in 0..<frames {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}

/// Janela que se declara chave sem o app vir para a frente: o foco do SwiftUI só anda numa janela chave.
private final class OffscreenKeyWindow: NSWindow {
    // Sem isto o AppKit traz a janela com barra de título de volta para dentro da tela.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
