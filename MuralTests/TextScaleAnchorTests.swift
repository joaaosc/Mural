import CoreGraphics
import MuralKit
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

    @Test("Zoom que alarga a coluna: escala e largura chegam juntas e a fração do texto no alto se mantém")
    func zoomWithWiderColumn() {
        // Janela de 1.240 pt: a coluna da nota vai de 719,2 a 1.150,72 pt quando a escala sobe de 1,0 a 1,6.
        let layout = ReadingLayout(pageSize: CGSize(width: 1240, height: 800))
        var anchor = TextScaleAnchor()
        _ = anchor.update(
            scale: 1, columnWidth: layout.noteWidth(scale: 1), oldVisibleMinY: 1000, oldContentHeight: 4000,
            newContentHeight: 4000)
        // Escala e largura já são as novas, mas o texto ainda não foi refeito: espera.
        #expect(
            anchor.update(
                scale: 1.6, columnWidth: layout.noteWidth(scale: 1.6), oldVisibleMinY: 1000, oldContentHeight: 4000,
                newContentHeight: 4000) == nil)
        // Fonte maior em coluna mais larga: o conteúdo ficou 15 % mais alto e o mesmo quarto do texto continua no alto.
        let target = anchor.update(
            scale: 1.6, columnWidth: layout.noteWidth(scale: 1.6), oldVisibleMinY: 1000, oldContentHeight: 4000,
            newContentHeight: 4600)
        #expect(target == 1150)
        // A largura útil cortou a coluna: subir a escala sem a largura mudar (já na largura útil) ainda reancora pela escala.
        #expect(layout.noteWidth(scale: 2.4) == layout.noteWidth(scale: 2.3))
        let atCap = anchor.update(
            scale: 2.3, columnWidth: layout.noteWidth(scale: 2.3), oldVisibleMinY: 1150, oldContentHeight: 4600,
            newContentHeight: 5000)
        #expect(atCap == 1250)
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
