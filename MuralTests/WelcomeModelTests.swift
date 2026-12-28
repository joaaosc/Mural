import AppKit
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Tela de boas-vindas")
@MainActor
struct WelcomeModelTests {
    /// Preferências isoladas: nunca as do app.
    private func makeDefaults() -> (defaults: UserDefaults, cleanup: () -> Void) {
        let name = "WelcomeModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    // MARK: Quando aparece

    @Test("Na primeira abertura aparece")
    func appearsOnFirstLaunch() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let shouldPresent = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: false, isAnotherSheetPresented: false)
        #expect(shouldPresent)
    }

    @Test("Depois de pular não aparece mais")
    func doesNotAppearAfterSkipping() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        WelcomeModel(defaults: defaults).skip()
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
        let shouldPresent = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: false, isAnotherSheetPresented: false)
        #expect(shouldPresent == false)
    }

    @Test("Depois de concluir não aparece mais")
    func doesNotAppearAfterFinishing() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults, startingAt: .local)
        #expect(model.continueOrFinish())
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
        let shouldPresent = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: false, isAnotherSheetPresented: false)
        #expect(shouldPresent == false)
    }

    @Test("Em modo de teste nunca aparece sozinha, mesmo sem a preferência")
    func neverAppearsWhileTesting() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let shouldPresent = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: true, isAnotherSheetPresented: false)
        #expect(shouldPresent == false)
        // O alvo de testes roda dentro do app: o próprio modo de execução tem de se reconhecer como teste.
        #expect(WelcomePolicy.isRunningTests)
    }

    @Test("Nunca aparece por cima de outra folha")
    func neverAppearsOverAnotherSheet() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let shouldPresent = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: false, isAnotherSheetPresented: true)
        #expect(shouldPresent == false)
    }

    @Test("Preferência ilegível não faz a tela insistir; texto de argumento de lançamento é lido")
    func unreadablePreference() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        defaults.set(["não", "é", "um", "booleano"], forKey: WelcomePolicy.hasSeenKey)
        #expect(WelcomePolicy.hasSeen(in: defaults))
        let blocked = WelcomePolicy.shouldPresentOnLaunch(
            defaults: defaults, isTesting: false, isAnotherSheetPresented: false)
        #expect(blocked == false)

        defaults.set("NO", forKey: WelcomePolicy.hasSeenKey)
        let seenAfterNo = WelcomePolicy.hasSeen(in: defaults)
        #expect(seenAfterNo == false, "`-hasSeenWelcome NO` chega como texto")
        defaults.set("YES", forKey: WelcomePolicy.hasSeenKey)
        #expect(WelcomePolicy.hasSeen(in: defaults))
    }

    // MARK: Navegação

    @Test("São quatro páginas enxutas, numeradas de 1 a 4, cada uma com título, frase e símbolo")
    func pages() {
        #expect(WelcomePage.allCases.count == 4)
        #expect(WelcomePage.allCases.map(\.number) == [1, 2, 3, 4])
        #expect(Set(WelcomePage.allCases.map(\.title)).count == 4)
        #expect(WelcomePage.allCases.allSatisfy { !$0.summary.isEmpty && !$0.symbol.isEmpty })
    }

    @Test("Avançar, voltar e ir direto a uma página respeitam os limites e atualizam o sentido")
    func navigationLimits() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults)
        #expect(model.isFirstPage)
        let wentBackAtStart = model.goToPreviousPage()
        #expect(wentBackAtStart == false, "na primeira página não há para onde voltar")
        #expect(model.index == 0)

        for expected in 1...3 {
            #expect(model.goToNextPage())
            #expect(model.index == expected)
            #expect(model.direction == .forward)
        }
        #expect(model.isLastPage)
        let wentForwardAtEnd = model.goToNextPage()
        #expect(wentForwardAtEnd == false, "na última página não há para onde avançar")
        #expect(model.index == 3)

        #expect(model.goToPreviousPage())
        #expect(model.index == 2)
        #expect(model.direction == .backward)
        #expect(model.isLastPage == false)

        #expect(model.go(to: 0))
        #expect(model.index == 0)
        #expect(model.direction == .backward)

        let sameIndex = model.go(to: 0)
        #expect(sameIndex == false)
        let outOfRange = model.go(to: 99)
        #expect(outOfRange == false)
    }

    @Test("O botão principal diz Começar só na última página e só ali conclui")
    func continueButton() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let model = WelcomeModel(defaults: defaults)
        for _ in 0..<3 {
            #expect(model.continueTitle == "Continuar")
            let finished = model.continueOrFinish()
            #expect(finished == false, "antes da última página só avança")
            #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey) == false, "avançar não grava nada")
        }
        #expect(model.isLastPage)
        #expect(model.continueTitle == "Começar")
        #expect(model.continueOrFinish())
        #expect(defaults.bool(forKey: WelcomePolicy.hasSeenKey))
    }

    @Test("Reabrir pelo menu começa do início e não desfaz o que já foi gravado")
    func reopening() {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        WelcomeModel(defaults: defaults).skip()
        let reopened = WelcomeModel(defaults: defaults)
        #expect(reopened.page == .workspace)
        reopened.skip()
        #expect(WelcomePolicy.hasSeen(in: defaults))
    }

    @Test("O pedido do menu é entregue uma vez só")
    func requestIsTakenOnce() {
        let requests = WelcomeRequests()
        let beforeRequest = requests.take()
        #expect(beforeRequest == false)
        requests.request()
        #expect(requests.isPending)
        #expect(requests.take())
        let secondTake = requests.take()
        #expect(secondTake == false)
    }

    // MARK: Demonstrações em memória

    @Test("Demonstração de organização reúne pasta com filhos, seta, chegada e tinta sem gravar no disco")
    func workspaceDemoContent() throws {
        let content = WelcomeDemoContentFactory.workspaceContent()
        #expect(content.arrivalID != nil)
        #expect(content.folderID != nil)
        #expect(content.model.rootItems.count == 3)
        if let folderID = content.folderID {
            #expect(content.model.children(of: folderID).count == 2)
        }
        #expect(content.model.board.connectors.count == 1)
        #expect(content.model.board.ink.count == content.initialStrokeCount)
        #expect(content.initialStrokeCount == 1)

        // Mutações em memória (mover, guardar na pasta e desenhar) não criam o diretório do modelo em disco.
        let arrivalID = try #require(content.arrivalID)
        content.model.move(arrivalID, to: BoardPoint(x: 420, y: 120))
        content.model.addStroke(
            InkStroke(
                points: [BoardPoint(x: 100, y: 100), BoardPoint(x: 180, y: 140)],
                width: 3, color: InkColor(red: 180, green: 20, blue: 20), tool: .pen))
        #expect(content.model.board.ink.count == 2)
        #expect(FileManager.default.fileExists(atPath: content.storeDirectory.path) == false)
    }

    @Test("Demonstração de dados alterna entre gráfico e tabela preservando linhas e sem gravar em disco")
    func dataDemoContentSwitchesBetweenChartAndTable() throws {
        let content = WelcomeDemoContentFactory.dataContent()
        #expect(content.model.board.connectors.count == 1)

        let initialItem = try #require(content.model.item(id: content.tableID))
        let initialTable = try #require(initialItem.table)
        #expect(initialTable.isValid)
        #expect(initialTable.rows.count == 5)
        #expect(initialTable.columns.count == 2)
        #expect(initialTable.showsChart)
        #expect(initialTable.chart?.kind == .bar)

        let switchedToTable = content.model.setChart(nil, isShown: false, for: content.tableID)
        #expect(switchedToTable)
        let asTable = try #require(content.model.item(id: content.tableID)?.table)
        #expect(asTable.showsChart == false)
        #expect(asTable.rows.count == 5)

        let pieChart = TableSnapshot.Chart(kind: .pie, category: 0, values: [1], title: content.chartTitle)
        let switchedToPie = content.model.setChart(pieChart, isShown: true, for: content.tableID)
        #expect(switchedToPie)
        let asPie = try #require(content.model.item(id: content.tableID)?.table)
        #expect(asPie.showsChart)
        #expect(asPie.chart?.kind == .pie)
        #expect(asPie.rows.count == 5)

        // ID inexistente recusa troca de gráfico e nada grava em disco.
        let missingResult = content.model.setChart(pieChart, isShown: true, for: UUID())
        #expect(missingResult == false)
        #expect(FileManager.default.fileExists(atPath: content.storeDirectory.path) == false)
    }

    @Test("Limites de arrasto e tinta respeitam a reserva superior e a barra flutuante inferior")
    func boardDemoClampsDragAndInkWithinSafeMargins() throws {
        let area = CGSize(width: 760, height: 360)
        let content = WelcomeDemoContentFactory.workspaceContent()
        let note = try #require(content.model.rootItems.first { $0.kind == .text })
        let noteSize = BoardLayout.size(of: note)

        // Arrasto muito acima ou abaixo dos controles flutuantes permanece dentro da área segura.
        let topClamped = WelcomeBoardDemo.clampedOrigin(CGPoint(x: -50, y: -20), for: note, in: area)
        #expect(topClamped.x == WelcomeBoardDemo.horizontalMargin)
        #expect(topClamped.y == WelcomeBoardDemo.topClearance)

        let bottomClamped = WelcomeBoardDemo.clampedOrigin(CGPoint(x: 2_000, y: 2_000), for: note, in: area)
        #expect(bottomClamped.y + noteSize.height <= Double(area.height) - WelcomeBoardDemo.bottomClearance + 0.001)

        // Traços de tinta respeitam os mesmos limites superior e inferior.
        let inkTop = WelcomeBoardDemo.clampedInkPoint(CGPoint(x: 0, y: 0), in: area)
        let inkBottom = WelcomeBoardDemo.clampedInkPoint(CGPoint(x: 1_000, y: 1_000), in: area)
        #expect(Double(inkTop.x) == WelcomeBoardDemo.horizontalMargin)
        #expect(Double(inkTop.y) == WelcomeBoardDemo.topClearance)
        #expect(Double(inkBottom.x) == Double(area.width) - WelcomeBoardDemo.horizontalMargin)
        #expect(Double(inkBottom.y) == Double(area.height) - WelcomeBoardDemo.bottomClearance)
    }

    @Test("Tinta adaptativa mantém contraste mínimo em todas as paletas e aparências, inclusive Marinho claro + alto contraste")
    func adaptivePenColorMeetsContrastAcrossAllPalettes() {
        let schemes: [ColorScheme] = [.light, .dark]
        let contrasts: [ColorSchemeContrast] = [.standard, .increased]
        for palette in ThemePalette.allCases where palette != .custom {
            for scheme in schemes {
                for contrast in contrasts {
                    let ink = WelcomeDemoContentFactory.adaptivePenColor(
                        for: palette, colorScheme: scheme, contrast: contrast)
                    let rgb = PaletteRGB(Double(ink.red) / 255, Double(ink.green) / 255, Double(ink.blue) / 255)
                    let tones = palette.tones(PaletteAppearance(colorScheme: scheme, contrast: contrast))
                    let minContrast = min(
                        PaletteRGB.contrastRatio(rgb, tones.canvas),
                        PaletteRGB.contrastRatio(rgb, tones.canvasDeep))
                    let minimum = contrast == .increased ? 4.4 : 3.4
                    #expect(
                        minContrast >= minimum,
                        "Contraste baixo (\(minContrast)) em \(palette.rawValue) (\(scheme), \(contrast))")
                }
            }
        }
    }

    @Test("ThemeStore.defaultColors acompanha defaultPalette mesmo quando um mural ativo tem tema próprio")
    func defaultColorsIgnoreActiveBoardThemeOverride() {
        let store = ThemeStore.shared
        let originalDefault = store.defaultPalette
        defer {
            store.defaultPalette = originalDefault
            store.activate(boardTheme: nil)
        }
        store.defaultPalette = .neutral
        store.activate(boardTheme: ThemePalette.navy.rawValue)
        #expect(store.palette == .navy)

        store.defaultPalette = .warm
        #expect(store.palette == .navy, "tema próprio do mural permanece preservado")
        #expect(store.defaultPalette == .warm)
        let expectedTone = ThemePalette.warm.tones(.light).canvas
        let activeBoardTone = ThemePalette.navy.tones(.light).canvas
        #expect(expectedTone != activeBoardTone)
    }

    // MARK: Renderização e acessibilidade hospedadas

    @Test("As quatro páginas e o tutorial expõem controles acessíveis e renderizam em claro e escuro")
    func hostedAccessibilityAndVisualCaptures() async throws {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }

        for page in WelcomePage.allCases {
            for dark in [false, true] {
                let host = OffscreenHost(
                    WelcomeSheet(defaults: defaults, startingAt: page, onClose: {})
                        .defaultAppStorage(defaults),
                    size: CGSize(width: 760, height: 560), dark: dark)
                defer { host.close() }
                // Dá tempo para a chegada da nota adesiva na página 1 concluir antes da captura.
                if page == .workspace {
                    try await Task.sleep(for: .milliseconds(980))
                } else {
                    try await Task.sleep(for: .milliseconds(80))
                }
                #expect(host.shows("welcome-sheet"))
                #expect(host.shows("welcome-back"))
                #expect(host.shows("welcome-skip"))
                #expect(host.shows("welcome-next"))
                #expect(host.shows("welcome-page-dots"))
                #expect(host.shows("welcome-demo-\(page.number)"))
                try host.capture("welcome-p\(page.number)-\(dark ? "dark" : "light")")
            }
        }

        for dark in [false, true] {
            let host = OffscreenHost(
                TutorialView(onClose: {})
                    .background(Color(nsColor: .windowBackgroundColor))
                    .defaultAppStorage(defaults),
                size: CGSize(width: 460, height: 390), dark: dark)
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(80))
            #expect(host.shows("tutorial-sheet"))
            #expect(host.shows("tutorial-previous"))
            #expect(host.shows("tutorial-next"))
            #expect(host.shows("tutorial-close"))
            #expect(host.shows("tutorial-hide-button"))
            #expect(host.shows("tutorial-page-dots"))
            try host.capture("tutorial-\(dark ? "dark" : "light")")
        }
    }
}

/// Janela fora da tela para validar acessibilidade e capturar PNG real sem tomar foco nem tela.
@MainActor
private final class OffscreenHost {
    let window: NSWindow
    let host: NSView

    init<Content: View>(_ view: Content, size: CGSize, dark: Bool) {
        let styled =
            view
            .environment(\.locale, Locale(identifier: "pt-BR"))
            .environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: size.width, height: size.height)
        host = NSHostingView(rootView: styled)
        window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: size.width, height: size.height),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    func shows(_ id: String) -> Bool {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var queue: [Any] = [host]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if Self.read(node, "accessibilityIdentifier") as? String == id { return true }
            queue += Self.read(node, "accessibilityChildren") as? [Any] ?? []
        }
        return false
    }

    func capture(_ name: String) throws {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "\(name).png")
    }

    private static func read(_ node: NSObject, _ getter: String) -> Any? {
        let selector = NSSelectorFromString(getter)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }
}
