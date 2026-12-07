import XCTest

extension XCUIApplication {
    /// Abre o app (ou o Editor) em português do Brasil, qualquer que seja o idioma do Mac. Os testes procuram textos em
    /// português, inclusive os que vêm do sistema (menu Janela, botões dos painéis); como o recuo do app é o inglês, num Mac
    /// em inglês eles sairiam em inglês. Todo lançamento dos testes de interface passa por aqui.
    @MainActor
    func launchInPortuguese() {
        // Os pares vêm ANTES de flags sem valor como "-uiTesting"; depois dela, o NSArgumentDomain leria "-AppleLanguages" como
        // valor de "-uiTesting" e descartaria "(pt-BR)".
        if !launchArguments.contains("-AppleLanguages") {
            launchArguments.insert(contentsOf: ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"], at: 0)
        }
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
