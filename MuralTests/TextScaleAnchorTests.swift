import CoreGraphics
import Testing

@testable import Mural

/// Âncora de leitura da nota e da lista: o mesmo trecho fica no alto quando a escala ou a largura da coluna mudam.
@MainActor
@Suite("Âncora de leitura ao mudar largura e escala")
struct TextScaleAnchorTests {
    @Test("Mudar a largura da coluna mantém a mesma fração do texto no alto")
    func widthChangeKeepsFraction() {
        var anchor = TextScaleAnchor()
        #expect(
            anchor.update(
                scale: 1, columnWidth: 600, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2000) == nil)
        // A coluna estreitou, mas o texto ainda não refluiu: espera.
        #expect(
            anchor.update(
                scale: 1, columnWidth: 500, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2000) == nil)
        // Altura nova chegou: o mesmo quarto do texto fica no alto.
        let target = anchor.update(
            scale: 1, columnWidth: 500, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2400)
        #expect(target == 600)
        // Uma vez só.
        #expect(
            anchor.update(
                scale: 1, columnWidth: 500, oldVisibleMinY: 600, oldContentHeight: 2400, newContentHeight: 2600) == nil)
    }

    @Test("Mesma largura e mesma escala: mudar a altura (imagem carregando) não move a leitura")
    func heightAloneDoesNotMove() {
        var anchor = TextScaleAnchor()
        _ = anchor.update(
            scale: 1, columnWidth: 600, oldVisibleMinY: 300, oldContentHeight: 1000, newContentHeight: 1000)
        #expect(
            anchor.update(
                scale: 1, columnWidth: 600, oldVisibleMinY: 300, oldContentHeight: 1000, newContentHeight: 1500) == nil)
    }

    @Test("Mudar escala e largura juntas converte uma vez, pela fração")
    func scaleAndWidthTogether() {
        var anchor = TextScaleAnchor()
        _ = anchor.update(
            scale: 1, columnWidth: 600, oldVisibleMinY: 200, oldContentHeight: 1000, newContentHeight: 1000)
        let target = anchor.update(
            scale: 1.2, columnWidth: 700, oldVisibleMinY: 200, oldContentHeight: 1000, newContentHeight: 1100)
        #expect(target == 220)
    }

    @Test("No topo continua no topo")
    func topStaysAtTop() {
        var anchor = TextScaleAnchor()
        _ = anchor.update(scale: 1, columnWidth: 600, oldVisibleMinY: -30, oldContentHeight: 800, newContentHeight: 800)
        #expect(
            anchor.update(
                scale: 1, columnWidth: 700, oldVisibleMinY: -30, oldContentHeight: 800, newContentHeight: 700) == 0)
    }
}
