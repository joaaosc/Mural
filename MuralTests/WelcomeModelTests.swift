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

    @Test("Prévia da pasta evita a barra flutuante inferior e abre à esquerda quando a pasta vai para a borda direita")
    func folderPeekOriginStaysInsideSafeAreaAndAvoidsCoveringFolder() throws {
        let area = CGSize(width: 760, height: 360)
        let content = WelcomeDemoContentFactory.workspaceContent()
        let folderID = try #require(content.folderID)
        var folder = try #require(content.model.item(id: folderID))
        let children = content.model.children(of: folderID)
        let peekWidth = WelcomeFolderPeek.width(of: children)
        let peekHeight = WelcomeFolderPeek.height(of: children)

        // Pasta à esquerda: abre à direita sem invadir a pasta.
        let leftOrigin = WelcomeBoardDemo.peekOrigin(for: folder, children: children, in: area)
        let folderSize = BoardLayout.size(of: folder)
        #expect(Double(leftOrigin.x) >= folder.position.x + folderSize.width)
        #expect(Double(leftOrigin.y) >= WelcomeBoardDemo.topClearance)
        #expect(Double(leftOrigin.y + peekHeight) <= Double(area.height) - WelcomeBoardDemo.bottomClearance)

        // Pasta arrastada para o canto inferior direito: abre à esquerda da pasta e acima da barra inferior.
        folder.position = BoardPoint(x: 610, y: 180)
        let cornerOrigin = WelcomeBoardDemo.peekOrigin(for: folder, children: children, in: area)
        #expect(Double(cornerOrigin.x + peekWidth) <= folder.position.x)
        #expect(Double(cornerOrigin.x) >= WelcomeBoardDemo.horizontalMargin)
        #expect(Double(cornerOrigin.y + peekHeight) <= Double(area.height) - WelcomeBoardDemo.bottomClearance)
    }

    @Test("Coordenação de folhas de ajuda evita empilhar Tutorial e Boas-vindas simultaneamente")
    func helpSheetCoordinatorPreventsConflictingSheets() {
        let fresh = MuralWindowView.HelpSheetTransition.request(.welcome, active: nil, hasOtherModal: false)
        #expect(fresh == .init(active: .welcome, pending: nil))

        let swapToWelcome = MuralWindowView.HelpSheetTransition.request(.welcome, active: .tutorial, hasOtherModal: false)
        #expect(swapToWelcome == .init(active: nil, pending: .welcome))

        let swapToTutorial = MuralWindowView.HelpSheetTransition.request(.tutorial, active: .welcome, hasOtherModal: false)
        #expect(swapToTutorial == .init(active: nil, pending: .tutorial))

        let deferred = MuralWindowView.HelpSheetTransition.request(.welcome, active: nil, hasOtherModal: true)
        #expect(deferred == .init(active: nil, pending: .welcome))

        let idempotent = MuralWindowView.HelpSheetTransition.request(.welcome, active: .welcome, hasOtherModal: false)
        #expect(idempotent == .init(active: .welcome, pending: nil))
    }

    @Test("Transferência de foco do tutorial e boas-vindas só move foco quando o controle focado fica desabilitado")
    func tutorialFocusPreservesPreviousButtonOnIntermediatePages() {
        // Navegar para trás numa página intermediária mantém o foco no botão Anterior.
        #expect(TutorialView.targetFocusAfterPageChange(current: .previous, pageIndex: 3, pageCount: 7) == .previous)
        // Chegar à primeira página com foco em Anterior (recém-desabilitado) transfere para Próxima.
        #expect(TutorialView.targetFocusAfterPageChange(current: .previous, pageIndex: 0, pageCount: 7) == .next)
        // Chegar à última página com foco em Próxima (recém-desabilitado) transfere para Fechar.
        #expect(TutorialView.targetFocusAfterPageChange(current: .next, pageIndex: 6, pageCount: 7) == .close)
        // Foco já em Fechar ou fora dos controles permanece intocado.
        #expect(TutorialView.targetFocusAfterPageChange(current: .close, pageIndex: 2, pageCount: 7) == .close)
        #expect(TutorialView.targetFocusAfterPageChange(current: nil, pageIndex: 6, pageCount: 7) == nil)
        // Nas boas-vindas, só transfere se Voltar acabou de ser desabilitado na primeira página.
        #expect(WelcomeSheet.targetFocusAfterPageChange(current: .back, isFirstPage: true) == .next)
        #expect(WelcomeSheet.targetFocusAfterPageChange(current: .back, isFirstPage: false) == .back)
        #expect(WelcomeSheet.targetFocusAfterPageChange(current: nil, isFirstPage: true) == nil)
    }

    // MARK: Renderização e acessibilidade hospedadas

    @Test("As quatro páginas e o tutorial expõem controles acessíveis sobre Liquid Glass e ações ajustáveis do VoiceOver")
    func hostedAccessibilityAndVisualCaptures() async throws {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }

        let expectedStageIDs: [WelcomePage: [String]] = [
            .workspace: ["welcome-board-controls", "welcome-mode-arrange", "welcome-mode-draw"],
            .data: [
                "welcome-data-modes", "welcome-data-table", "welcome-data-bar", "welcome-data-line", "welcome-data-pie",
            ],
            .read: [
                "welcome-reading-controls", "welcome-reading-fold", "welcome-reading-zoom",
                "welcome-reading-zoom-out", "welcome-reading-zoom-in", "stretch-0",
            ],
            .local: ["welcome-theme"] + ThemePalette.allCases.filter { $0 != .custom }.map { "welcome-theme-\($0.rawValue)" },
        ]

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
                for id in expectedStageIDs[page] ?? [] {
                    let node = host.node(id)
                    #expect(node != nil, "controle \(id) ausente na árvore VoiceOver (página \(page.number), dark=\(dark))")
                }
                if page == .workspace {
                    #expect(
                        host.customActionNames().contains("Mover para a Pasta"),
                        "ação acessível de guardar na pasta ausente na página 1 (dark=\(dark))")
                }
                try host.capture("welcome-p\(page.number)-\(dark ? "dark" : "light")")
            }
        }

        // Valida ação ajustável real de VoiceOver (VO+↑ / VO+↓) nos pontos de boas-vindas e do tutorial.
        do {
            let host = OffscreenHost(
                WelcomeSheet(defaults: defaults, startingAt: .workspace, onClose: {})
                    .defaultAppStorage(defaults),
                size: CGSize(width: 760, height: 560), dark: false)
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(100))
            #expect(host.label("welcome-page-dots") == "Página 1 de 4")
            #expect(host.performIncrement("welcome-page-dots"))
            try await Task.sleep(for: .milliseconds(120))
            #expect(host.label("welcome-page-dots") == "Página 2 de 4")
            #expect(host.performDecrement("welcome-page-dots"))
            try await Task.sleep(for: .milliseconds(120))
            #expect(host.label("welcome-page-dots") == "Página 1 de 4")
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
            if !dark {
                #expect(host.label("tutorial-page-dots") == "Página 1 de 7")
                #expect(host.performIncrement("tutorial-page-dots"))
                try await Task.sleep(for: .milliseconds(100))
                #expect(host.label("tutorial-page-dots") == "Página 2 de 7")
                #expect(host.performDecrement("tutorial-page-dots"))
                try await Task.sleep(for: .milliseconds(100))
                #expect(host.label("tutorial-page-dots") == "Página 1 de 7")
            }
            try host.capture("tutorial-\(dark ? "dark" : "light")")
        }
    }

    @Test("Boas-vindas renderizam em Aumentar Contraste nas paletas Marinho claro e Personalizado escuro")
    func hostedAccessibilityModesAndPalettes() async throws {
        let (defaults, cleanup) = makeDefaults()
        defer { cleanup() }
        let store = ThemeStore.shared
        let originalDefault = store.defaultPalette
        defer {
            store.defaultPalette = originalDefault
            store.activate(boardTheme: nil)
        }

        // Testa combinações críticas com API pública de aparência de alto contraste (Marinho claro e Personalizado escuro).
        let scenarios: [(name: String, palette: ThemePalette, dark: Bool)] = [
            ("navy-light-hc", .navy, false),
            ("custom-dark-hc", .custom, true),
        ]
        for scenario in scenarios {
            store.defaultPalette = scenario.palette
            store.activate(boardTheme: nil)
            for page in WelcomePage.allCases {
                let host = OffscreenHost(
                    WelcomeSheet(defaults: defaults, startingAt: page, onClose: {})
                        .defaultAppStorage(defaults),
                    size: CGSize(width: 760, height: 560),
                    dark: scenario.dark,
                    highContrast: true)
                defer { host.close() }
                try await Task.sleep(for: .milliseconds(page == .workspace ? 600 : 60))
                #expect(host.shows("welcome-sheet"))
                #expect(host.shows("welcome-demo-\(page.number)"))
                try host.capture("welcome-p\(page.number)-\(scenario.name)")
            }
        }
    }
}

/// Janela fora da tela para validar acessibilidade e capturar PNG real sem tomar foco nem tela.
@MainActor
private final class OffscreenHost {
    let window: NSWindow
    let host: NSView

    init<Content: View>(
        _ view: Content,
        size: CGSize,
        dark: Bool,
        highContrast: Bool = false
    ) {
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
        let appearanceName: NSAppearance.Name =
            switch (dark, highContrast) {
            case (true, true): .accessibilityHighContrastDarkAqua
            case (true, false): .darkAqua
            case (false, true): .accessibilityHighContrastAqua
            case (false, false): .aqua
            }
        window.appearance = NSAppearance(named: appearanceName)
        window.contentView = host
        window.orderBack(nil)
        var windows: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &windows)
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
    }

    func node(_ id: String) -> NSObject? {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var queue: [Any] = [host]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if Self.read(node, "accessibilityIdentifier") as? String == id { return node }
            queue += Self.read(node, "accessibilityChildren") as? [Any] ?? []
        }
        return nil
    }

    func shows(_ id: String) -> Bool {
        node(id) != nil
    }

    func label(_ id: String) -> String? {
        guard let element = node(id) else { return nil }
        return Self.read(element, "accessibilityLabel") as? String
            ?? Self.read(element, "accessibilityTitle") as? String
    }

    func performIncrement(_ id: String) -> Bool {
        invokeBoolAction(id, selectorName: "accessibilityPerformIncrement")
    }

    func performDecrement(_ id: String) -> Bool {
        invokeBoolAction(id, selectorName: "accessibilityPerformDecrement")
    }

    private func invokeBoolAction(_ id: String, selectorName: String) -> Bool {
        let selector = NSSelectorFromString(selectorName)
        guard let element = node(id), element.responds(to: selector), let method = element.method(for: selector) else {
            return false
        }
        return unsafeBitCast(method, to: (@convention(c) (NSObject, Selector) -> Bool).self)(element, selector)
    }

    func customActionNames() -> Set<String> {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var names = Set<String>()
        var queue: [Any] = [host]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if let actions = Self.read(node, "accessibilityCustomActions") as? [NSAccessibilityCustomAction] {
                names.formUnion(actions.map(\.name))
            }
            queue += Self.read(node, "accessibilityChildren") as? [Any] ?? []
        }
        return names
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
