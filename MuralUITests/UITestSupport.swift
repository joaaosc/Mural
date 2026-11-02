import XCTest

extension XCUIApplication {
    /// A janela de teste abre sempre grande (1240×800, ou a área visível em tela menor). Se vier menor, o mural fica com a barra
    /// lateral recolhida e cartões fora de alcance; o aviso mostra o quadro em vez de um "Not hittable" solto. Vale para o lançador de
    /// todos os alvos de interface.
    @MainActor
    func assertDefaultWindowSize(file: StaticString = #filePath, line: UInt = #line) {
        let frame = windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(frame.width, 1000, "janela de teste menor que o esperado: \(frame)", file: file, line: line)
    }
}
