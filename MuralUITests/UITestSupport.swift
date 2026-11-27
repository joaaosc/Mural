import XCTest

extension XCUIApplication {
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
}
