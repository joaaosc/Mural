import XCTest

extension XCUIApplication {
    /// Abre o app (ou o Editor) no idioma e região pedidos, garantindo que `-AppleLanguages` e `-AppleLocale` fiquem sempre
    /// antes de flags sem valor como `-uiTesting` (depois delas, o `NSArgumentDomain` descartaria o par).
    @MainActor
    func launch(language: String, locale: String) {
        if let index = launchArguments.firstIndex(of: "-AppleLanguages"), index + 1 < launchArguments.count {
            launchArguments.removeSubrange(index...(index + 1))
        }
        if let index = launchArguments.firstIndex(of: "-AppleLocale"), index + 1 < launchArguments.count {
            launchArguments.removeSubrange(index...(index + 1))
        }
        launchArguments.insert(contentsOf: ["-AppleLanguages", "(\(language))", "-AppleLocale", locale], at: 0)
        launch()
    }

    /// Abre o app (ou o Editor) em português do Brasil, qualquer que seja o idioma do Mac. Os testes procuram textos em
    /// português, inclusive os que vêm do sistema (menu Janela, botões dos painéis); como o recuo do app é o inglês, num Mac
    /// em inglês eles sairiam em inglês. Todo lançamento dos testes de interface passa por aqui.
    @MainActor
    func launchInPortuguese() {
        // Os pares vêm ANTES de flags sem valor como "-uiTesting"; depois dela, o NSArgumentDomain leria "-AppleLanguages" como
        // valor de "-uiTesting" e descartaria "(pt-BR)". Mesmo se o chamador já passar "-AppleLanguages"/"-AppleLocale", os pares
        // sobem para o início para nunca ficarem atrás de uma flag sem valor.
        var prefix: [String] = []
        if let index = launchArguments.firstIndex(of: "-AppleLanguages"), index + 1 < launchArguments.count {
            prefix += Array(launchArguments[index...(index + 1)])
            launchArguments.removeSubrange(index...(index + 1))
        } else {
            prefix += ["-AppleLanguages", "(pt-BR)"]
        }
        if let index = launchArguments.firstIndex(of: "-AppleLocale"), index + 1 < launchArguments.count {
            prefix += Array(launchArguments[index...(index + 1)])
            launchArguments.removeSubrange(index...(index + 1))
        } else if prefix[1] == "(pt-BR)" {
            prefix += ["-AppleLocale", "pt_BR"]
        }
        launchArguments.insert(contentsOf: prefix, at: 0)
        launch()
    }

    /// A janela de teste abre sempre grande (1240×800, ou a área visível em tela menor), ou com a largura de
    /// `-uiTestingWindowWidth` quando `width` é dado. Se vier outra, o mural fica com a barra lateral recolhida e cartões fora de
    /// alcance; o aviso mostra o quadro em vez de um "Not hittable" solto. Vale para o lançador de todos os alvos de interface.
    @MainActor
    func assertDefaultWindowSize(width: CGFloat? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let window = windows.firstMatch
        // A janela pode nascer no quadro guardado da última vez (lado a lado, por exemplo) e só então ir para o tamanho de teste:
        // lida no instante do lançamento, a largura era a antiga e o teste parava aqui sem ter feito nada.
        let matches = NSPredicate { _, _ in
            if let width { return abs(window.frame.width - width) < 2 }
            return window.frame.width >= 1000
        }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: matches, object: nil)], timeout: 5)
        let frame = window.frame
        let expected = width.map { "\(Int($0)) pt de largura" } ?? "pelo menos 1000 pt de largura"
        let ok = width.map { abs(frame.width - $0) < 2 } ?? (frame.width >= 1000)
        XCTAssertTrue(
            ok,
            "janela de teste com \(frame); esperado \(expected). Um gerenciador de janelas (AeroSpace, Rectangle, Stage Manager) ou uma tela menor que a janela muda o tamanho: desligue-o antes do lote",
            file: file, line: line)
    }

    /// O item `title` da barra de menus, pronto para o clique. A barra de menus do sistema pode ficar escondida (aparece só com o
    /// ponteiro no topo da tela): o ponteiro vai ao topo, e o teste espera o item poder ser clicado.
    @MainActor
    func revealedMenuBarItem(_ title: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let menuBar = menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir", file: file, line: line)
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let item = menuBars.menuBarItems[title].firstMatch
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: item)
        XCTAssertEqual(
            XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu \(title) deveria aparecer no topo da tela",
            file: file, line: line)
        return item
    }
}

/// Textos esperados do `Editor do Buvard.app` quando aberto pelo Buvard via `NSWorkspace`: o sandbox impede repassar
/// `-AppleLanguages`, então o auxiliar usa o idioma preferido do macOS (que pode ser inglês num Mac em inglês mesmo com o Buvard
/// aberto em português pelos testes).
struct HelperLocalization {
    let appName: String
    let formatMenu: String
    let pasteButton: String
    let threeWords: String
    let pastedPrefix: String
    let pastedSuffix: String
    let cancelledInBuvard: String

    /// Idioma que o auxiliar escolhe ao abrir pelo `NSWorkspace` neste Mac. Lê o domínio persistente do auxiliar ou o global do
    /// macOS (não `Locale.preferredLanguages` do runner, que recebe `-AppleLanguages (pt-BR)` do esquema de testes).
    static var system: HelperLocalization {
        let helperDomain = UserDefaults.standard.persistentDomain(forName: "com.joaocosta.Mural.Editor")
        let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let preferred =
            (helperDomain?["AppleLanguages"] as? [String])
            ?? (globalDomain?["AppleLanguages"] as? [String])
            ?? Locale.preferredLanguages
        let chosen =
            Bundle.preferredLocalizations(
                from: ["pt-BR", "en", "es", "de", "fr"],
                forPreferences: preferred
            ).first ?? "en"
        switch chosen {
        case "pt-BR":
            return HelperLocalization(
                appName: "Editor do Buvard", formatMenu: "Formatar", pasteButton: "Colar no Mural…",
                threeWords: "3 palavras", pastedPrefix: "Colado em ", pastedSuffix: "",
                cancelledInBuvard: "Cancelado no Buvard")
        case "es":
            return HelperLocalization(
                appName: "Editor de Buvard", formatMenu: "Formato", pasteButton: "Pegar en tablero…",
                threeWords: "3 palabras", pastedPrefix: "Pegado en ", pastedSuffix: "",
                cancelledInBuvard: "Cancelado en Buvard")
        case "de":
            return HelperLocalization(
                appName: "Buvard-Editor", formatMenu: "Format", pasteButton: "In Board einfügen…",
                threeWords: "3 Wörter", pastedPrefix: "In ", pastedSuffix: " eingefügt",
                cancelledInBuvard: "In Buvard abgebrochen")
        case "fr":
            return HelperLocalization(
                appName: "Éditeur Buvard", formatMenu: "Format", pasteButton: "Coller dans le tableau…",
                threeWords: "3 mots", pastedPrefix: "Collé dans ", pastedSuffix: "",
                cancelledInBuvard: "Annulé dans Buvard")
        default:
            return HelperLocalization(
                appName: "Buvard Editor", formatMenu: "Format", pasteButton: "Paste to Board…",
                threeWords: "3 words", pastedPrefix: "Pasted to ", pastedSuffix: "",
                cancelledInBuvard: "Canceled in Buvard")
        }
    }

    func pastedBoardName(from status: String) -> String {
        var text = status.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pastedPrefix.isEmpty, text.hasPrefix(pastedPrefix) { text.removeFirst(pastedPrefix.count) }
        if !pastedSuffix.isEmpty, text.hasSuffix(pastedSuffix) { text.removeLast(pastedSuffix.count) }
        return text
    }
}
