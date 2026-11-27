import AppKit
import Carbon.HIToolbox
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O Tab percorre a janela real (barra da janela, lista de murais, galeria) e passa pelos botões da lista.
///
/// A janela fica fora da tela e o app não é ativado: o Tab é dado dentro do processo, sem tomar o teclado de ninguém. O foco é
/// lido só pelo AppKit, nunca pela acessibilidade: cada botão do SwiftUI com o teclado é um `KeyViewProxy`, e o quadro dele diz
/// onde está. Ler a árvore de acessibilidade faria do teste um cliente dela, e com um cliente ligado (leitor de tela,
/// gerenciador de janelas, o próprio teste de interface) o SwiftUI monta o ciclo do Tab de outro jeito: o teste passaria onde
/// quem usa o app sem nada disso não chega à lista.
@Suite("Tab na lista de murais")
@MainActor
struct SidebarKeyboardReachTests {
    /// Como o campo de busca recebeu o teclado: pelo Tab (navegação por teclado ligada) ou por um clique (desligada).
    enum Arrival: String, CaseIterable {
        case tab, click
    }

    @Test("O Tab que sai do campo de busca cai na lista, e cada volta passa por ela", .serialized, arguments: Arrival.allCases)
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

        let field = try #require(Self.findField(in: window.contentView), "o campo de busca não foi achado na janela")
        switch arrival {
        case .tab:
            for _ in 0..<30 where !Self.isFieldEditor(window.firstResponder) {
                try pressTab(in: window)
                try await settle(window, frames: 2)
            }
        case .click:
            window.makeFirstResponder(field)
        }
        try await settle(window)
        #expect(Self.isFieldEditor(window.firstResponder), "o campo não recebeu o teclado (\(arrival.rawValue))")
        let list = Self.listArea(in: window, field: field)

        // Um Tab sai do campo e cai na lista.
        try pressTab(in: window)
        try await settle(window)
        let first = Stop(window: window, list: list)
        #expect(first.isInSidebarList, "o Tab depois do campo não parou na lista (\(arrival.rawValue)): \(first.description)")

        var path: [Stop] = []
        for _ in 0..<60 {
            path.append(Stop(window: window, list: list))
            try pressTab(in: window)
            try await settle(window, frames: 2)
        }
        let period = Self.period(of: path.map(\.description)) ?? path.count
        let lap = path.prefix(period)
        let listStops = lap.filter(\.isInSidebarList).count
        let trace = lap.map(\.description).joined(separator: "\n")
        #expect(listStops >= 1, "\(arrival.rawValue): \(period) paradas por volta, \(listStops) na lista:\n\(trace)")
    }

    private static func isFieldEditor(_ responder: NSResponder?) -> Bool {
        (responder as? NSTextView)?.isFieldEditor == true
    }

    private static func allViews(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return [view] + view.subviews.flatMap { allViews(in: $0) }
    }

    /// O campo de busca, o único `NSTextField` editável da janela sem aba aberta. Pelo id de acessibilidade não: perguntar
    /// pela acessibilidade já a liga.
    private static func findField(in view: NSView?) -> NSView? {
        allViews(in: view).first { ($0 as? NSTextField)?.isEditable == true }
    }

    /// A faixa da lista em coordenadas da janela, medida na própria janela: na coluna da barra lateral, entre o pé do campo de
    /// busca e o topo dos botões do rodapé (Ajustes e Sair, botões do AppKit na mesma coluna, embaixo).
    private static func listArea(in window: NSWindow, field: NSView) -> CGRect {
        let fieldFrame = field.convert(field.bounds, to: nil)
        let footerTop =
            allViews(in: window.contentView).compactMap { $0 as? NSButton }
            .map { $0.convert($0.bounds, to: nil) }
            .filter { $0.maxX <= MuralsSidebar.width && $0.maxY < fieldFrame.minY }
            .map(\.maxY).max() ?? 0
        return CGRect(x: 0, y: footerTop, width: MuralsSidebar.width, height: fieldFrame.minY - footerTop)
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

    /// Uma parada do Tab: quem tem o teclado no AppKit e onde ele está na janela.
    @MainActor
    private struct Stop {
        let description: String
        let isInSidebarList: Bool

        init(window: NSWindow, list: CGRect) {
            let responder = window.firstResponder
            let kind = responder.map { String(describing: type(of: $0)) } ?? "nil"
            let frame = (responder as? NSView).flatMap { $0.window == nil ? nil : $0.convert($0.bounds, to: nil) } ?? .null
            description = "\(kind) \(frame.isNull ? "-" : "\(frame.integral)")"
            // Cada botão do SwiftUI com o teclado é um `KeyViewProxy` do tamanho do botão; os do rodapé são botões do AppKit.
            isInSidebarList = kind == "KeyViewProxy" && !frame.isNull && list.insetBy(dx: -1, dy: -1).contains(frame)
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
