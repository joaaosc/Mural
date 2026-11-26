import XCTest

extension XCUIApplication {
    /// A janela de teste abre sempre grande (1240×800, ou a área visível em tela menor). Se vier menor, o mural fica com a barra
    /// lateral recolhida e cartões fora de alcance; o aviso mostra o quadro em vez de um "Not hittable" solto. Vale para o lançador de
    /// todos os alvos de interface.
    @MainActor
    func assertDefaultWindowSize(file: StaticString = #filePath, line: UInt = #line) {
        let window = windows.firstMatch
        // A janela pode nascer no quadro guardado da última vez (lado a lado, por exemplo) e só então ir para o tamanho de teste:
        // lida no instante do lançamento, a largura era a antiga e o teste parava aqui sem ter feito nada.
        let large = NSPredicate { _, _ in window.frame.width >= 1000 }
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: large, object: nil)], timeout: 5)
        let frame = window.frame
        XCTAssertGreaterThanOrEqual(frame.width, 1000, "janela de teste menor que o esperado: \(frame)", file: file, line: line)
    }
}
