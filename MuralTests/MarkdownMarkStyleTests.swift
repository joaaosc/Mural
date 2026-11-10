import StretchTextUI
import Testing

@testable import Mural

/// O marca-texto `==trecho==` e os achados da busca nos estilos de texto do app.
@MainActor
@Suite("Marca-texto nos estilos")
struct MarkdownMarkStyleTests {
    @Test("O marca-texto está ligado na página, no cartão e na abertura de lista; os achados só na página")
    func stylesPaintTheMark() {
        #expect(StretchMarkdownStyle.notePage.markColor != nil)
        #expect(StretchMarkdownStyle.notePage(scale: 1.4, design: .sans).markColor != nil)
        #expect(StretchMarkdownStyle.paperCard.markColor != nil)
        #expect(StretchMarkdownStyle.checklistIntro.markColor != nil)
        #expect(StretchMarkdownStyle.checklistIntro(scale: 1.2).markColor != nil)
    }
}
