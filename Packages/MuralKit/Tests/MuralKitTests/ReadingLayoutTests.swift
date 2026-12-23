import CoreGraphics
import Testing

@testable import MuralKit

@Suite("Largura de leitura da página do cartão")
struct ReadingLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat = 800) -> ReadingLayout {
        ReadingLayout(available: CGSize(width: width, height: height))
    }

    @Test("Sem medida, a página fica com os valores de antes")
    func unmeasuredPageKeepsPreviousValues() {
        let empty = layout(0, 0)
        #expect(empty.noteWidth == 600)
        #expect(empty.noteEditorWidth == 680)
        #expect(empty.formWidth == 560)
        #expect(empty.pdfWidth == 900)
        #expect(empty.stickySide == 420)
        #expect(empty.musicTracksWidth == 640)
        #expect(empty.musicArtworkSide == 240)
        #expect(empty.imageSize(aspectRatio: 1.5) == .zero)
    }

    @Test("Página centrada: 110 pt de margem em página larga, até 40 numa janela estreita, sem cortar o conteúdo")
    func centeredPageMargin() {
        #expect(layout(0).centeredPageMargin == 110, "sem medida, a margem de antes")
        #expect(ReadingLayout(pageSize: CGSize(width: 1_200, height: 800)).centeredPageMargin == 110)
        #expect(ReadingLayout(pageSize: CGSize(width: 700, height: 800)).centeredPageMargin == 110)
        #expect(ReadingLayout(pageSize: CGSize(width: 600, height: 800)).centeredPageMargin == 60)
        // A menor janela do app (520 pt): sobram 440 pt de conteúdo, e não 300.
        #expect(ReadingLayout(pageSize: CGSize(width: 520, height: 800)).centeredPageMargin == 40)
        #expect(ReadingLayout(pageSize: CGSize(width: 300, height: 800)).centeredPageMargin == 40)
    }

    @Test("A medida da página é arredondada para baixo em degraus de 8 pt")
    func pageSizeIsStepped() {
        #expect(ReadingLayout.steppedPageSize(CGSize(width: 1240, height: 800)) == CGSize(width: 1240, height: 800))
        #expect(ReadingLayout.steppedPageSize(CGSize(width: 1247.9, height: 807)) == CGSize(width: 1240, height: 800))
        #expect(ReadingLayout.steppedPageSize(CGSize(width: 7, height: 0)) == CGSize(width: 0, height: 0))
        // Vários quadros do arrastar caem no mesmo degrau: a coluna não muda.
        let widths: [CGFloat] = [1241, 1243.5, 1246, 1247.99]
        let columns = Set(widths.map { ReadingLayout(pageSize: ReadingLayout.steppedPageSize(CGSize(width: $0, height: 800))).noteWidth })
        #expect(columns.count == 1)
    }

    @Test("Medida inválida vira zero em vez de quebrar o layout")
    func invalidMeasureIsSanitized() {
        let invalid = ReadingLayout(available: CGSize(width: -.infinity, height: .nan))
        #expect(invalid.available == .zero)
        #expect(invalid.noteWidth == 600)
    }

    @Test("Tamanho da página desconta as margens laterais")
    func pageSizeSubtractsSideMargins() {
        let page = ReadingLayout(pageSize: CGSize(width: 1240, height: 800))
        #expect(page.available == CGSize(width: 1160, height: 800))
    }

    @Test(
        "Nota: 62 % da largura entre 600 e 1.100",
        arguments: [
            (CGFloat(900), CGFloat(600)), (1000, 620), (1160, 719.2), (1500, 930), (1774.2, 1100), (3000, 1100),
        ])
    func noteClamp(width: CGFloat, expected: CGFloat) {
        #expect(abs(layout(width).noteWidth - expected) < 0.001)
        #expect(abs(layout(width).noteEditorWidth - (expected + 80)) < 0.001)
    }

    @Test(
        "Lista, lembrete e contato: 55 % entre 560 e 900",
        arguments: [
            (CGFloat(800), CGFloat(560)), (1200, 660), (2000, 900),
        ])
    func formClamp(width: CGFloat, expected: CGFloat) {
        #expect(abs(layout(width).formWidth - expected) < 0.001)
        for kind in [ItemKind.checklist, .reminder, .contact] {
            #expect(layout(width).column(for: kind).width == layout(width).formWidth)
        }
    }

    @Test(
        "PDF: largura menos 128, entre 900 e 1.400",
        arguments: [
            (CGFloat(600), CGFloat(900)), (1160, 1032), (2000, 1400),
        ])
    func pdfClamp(width: CGFloat, expected: CGFloat) {
        #expect(abs(layout(width).pdfWidth - expected) < 0.001)
    }

    @Test("Post-it: 60 % do lado menor entre 420 e 720")
    func stickyUsesSmallerSide() {
        #expect(abs(layout(1160, 800).stickySide - 480) < 0.001)
        #expect(layout(500, 1600).stickySide == 420)
        #expect(layout(3000, 1400).stickySide == 720)
        let column = layout(1160, 800).column(for: .sticky)
        #expect(column.width == column.maxHeight)
    }

    @Test("Música: faixas até 800 e capa de 240 a 320")
    func musicGrowsOnWideScreens() {
        #expect(layout(900).musicTracksWidth == 640)
        #expect(abs(layout(1200).musicTracksWidth - 720) < 0.001)
        #expect(layout(2000).musicTracksWidth == 800)
        #expect(layout(900).musicArtworkSide == 240)
        #expect(abs(layout(1300).musicArtworkSide - 286) < 0.001)
        #expect(layout(2000).musicArtworkSide == 320)
    }

    @Test("Foto: até 85 % da altura livre, nunca menos que 62 % da página")
    func imageHeight() {
        // 800 de altura: 0,85 × (800 − 190) = 518,5 > 0,62 × 800 = 496.
        #expect(abs(layout(1160, 800).imageMaxHeight - 518.5) < 0.001)
        // Página baixa: os 62 % de antes ganham.
        #expect(abs(layout(1160, 400).imageMaxHeight - 248) < 0.001)
    }

    @Test("Foto: a largura desconta paleta, metadados e espaços")
    func imageWidth() {
        // 1.160 − 220 de metadados − 30 de paleta − 2 × 22 de espaço.
        #expect(abs(layout(1160).imageMaxWidth - 866) < 0.001)
        #expect(layout(0).imageMaxWidth == 0, "sem medida")
        let column = layout(1160, 800).column(for: .image)
        #expect(column.width == layout(1160).imageMaxWidth)
        #expect(column.maxHeight == layout(1160, 800).imageMaxHeight)
    }

    @Test("Página estreita: a foto nunca fica menor que 120 pt e os metadados saem de cena")
    func narrowPageKeepsPhotoReadable() {
        // 414 = 294 de colunas e espaços + 120 da foto: é o limite.
        #expect(layout(414).showsMetadataColumn)
        #expect(layout(414).imageMaxWidth == 120)
        #expect(!layout(413).showsMetadataColumn)
        #expect(layout(200).imageMaxWidth == 148, "só a paleta e um espaço ao lado da foto")
        #expect(layout(100).imageMaxWidth == 120)
        #expect(layout(100).imageSize(aspectRatio: 1).width == 120)
        #expect(layout(0).showsMetadataColumn, "ainda sem medida")
    }

    @Test("Fotos muito largas e muito altas cabem no espaço, na proporção")
    func extremeAspectRatios() {
        let page = layout(1160, 800)
        let wide = page.imageSize(aspectRatio: 10)
        #expect(wide.width == page.imageMaxWidth)
        #expect(abs(wide.width / wide.height - 10) < 0.001)
        let tall = page.imageSize(aspectRatio: 0.1)
        #expect(abs(tall.height - page.imageMaxHeight) < 0.001)
        #expect(abs(tall.width / tall.height - 0.1) < 0.001)
        // Em página estreita a foto 10:1 respeita o piso de 120 pt.
        #expect(layout(100).imageSize(aspectRatio: 10).width == 120)
    }

    @Test("Foto ajustada mantém a proporção e respeita os dois limites")
    func imageFit() {
        let page = layout(1160, 800)
        // Paisagem larga: limitada pela largura.
        let panorama = page.imageSize(aspectRatio: 4)
        #expect(panorama.width == page.imageMaxWidth)
        #expect(abs(panorama.width / panorama.height - 4) < 0.001)
        // Retrato: limitado pela altura.
        let portrait = page.imageSize(aspectRatio: 0.75)
        #expect(abs(portrait.height - page.imageMaxHeight) < 0.001)
        #expect(abs(portrait.width / portrait.height - 0.75) < 0.001)
        // Proporção inválida vira quadrado.
        let square = page.imageSize(aspectRatio: .nan)
        #expect(abs(square.width - square.height) < 0.001)
    }

    @Test("Link, vídeo e pasta usam a largura toda")
    func fullWidthKinds() {
        for kind in [ItemKind.link, .video, .folder] {
            #expect(layout(1160).column(for: kind).width == nil)
        }
        #expect(layout(1160).column(for: .text).width == layout(1160).noteWidth)
        #expect(layout(1160).column(for: .pdf).width == layout(1160).pdfWidth)
        #expect(layout(1160).column(for: .music).width == layout(1160).musicTracksWidth)
    }

    // MARK: Zoom do texto: a coluna acompanha a escala

    /// Página com a largura da JANELA dada (o `init(pageSize:)` desconta as margens laterais).
    private func page(_ windowWidth: CGFloat) -> ReadingLayout {
        ReadingLayout(pageSize: CGSize(width: windowWidth, height: 800))
    }

    @Test("Na escala 1 a coluna é a de antes, em janelas de 800, 1.240 e 1.680")
    func scaleOneKeepsPreviousColumns() {
        // (janela, nota, lista): 62 % e 55 % da largura útil, com os mínimos 600 e 560.
        let expected: [(CGFloat, CGFloat, CGFloat)] = [(800, 600, 560), (1240, 719.2, 638), (1680, 992, 880)]
        for (window, note, form) in expected {
            let layout = page(window)
            #expect(abs(layout.noteWidth(scale: 1) - note) < 0.001, "nota em \(window)")
            #expect(abs(layout.formWidth(scale: 1) - form) < 0.001, "lista em \(window)")
            #expect(layout.noteWidth(scale: 1) == layout.noteWidth)
            #expect(layout.formWidth(scale: 1) == layout.formWidth)
            #expect(layout.noteEditorWidth == layout.noteWidth + 80, "a edição não tem escala")
        }
    }

    @Test(
        "Com escala, a coluna cresce na proporção até a largura útil e nunca passa dela",
        arguments: [
            // (janela, escala, nota, lista)
            (CGFloat(1240), CGFloat(1.6), CGFloat(1150.72), CGFloat(1020.8)),
            (1240, 2.4, 1160, 1160),
            (1680, 1.6, 1587.2, 1408),
            (1680, 2.4, 1600, 1600),
            (2560, 1.6, 1760, 1440),
            (2560, 2.4, 2480, 2160),
            (3440, 1.6, 1760, 1440),
            (3440, 2.4, 2640, 2160),
            (5120, 1.6, 1760, 1440),
            (5120, 2.4, 2640, 2160),
        ])
    func columnGrowsWithScale(window: CGFloat, scale: CGFloat, note: CGFloat, form: CGFloat) {
        let layout = page(window)
        #expect(abs(layout.noteWidth(scale: scale) - note) < 0.001)
        #expect(abs(layout.formWidth(scale: scale) - form) < 0.001)
        #expect(layout.noteWidth(scale: scale) <= layout.available.width)
        #expect(layout.formWidth(scale: scale) <= layout.available.width)
        // A conta crua (base × escala) só é cortada pela largura útil.
        #expect(layout.noteWidth(scale: scale) == min(layout.noteWidth * scale, layout.available.width))
    }

    @Test("Janela estreita: a coluna não passa da largura que a janela dá, nem encolhe abaixo da de antes")
    func narrowWindowKeepsFloor() {
        let narrow = ReadingLayout(available: CGSize(width: 500, height: 800))
        #expect(narrow.noteWidth(scale: 2.4) == 600)
        #expect(narrow.formWidth(scale: 2.4) == 560)
        #expect(layout(0).noteWidth(scale: 2.4) == 600, "sem medida")
    }

    @Test("Escala inválida ou abaixo de 1 vale 1")
    func invalidScaleIsOne() {
        let layout = page(1240)
        for scale in [CGFloat.nan, .infinity, -2, 0, 0.5] {
            #expect(layout.noteWidth(scale: scale) == layout.noteWidth)
            #expect(layout.formWidth(scale: scale) == layout.formWidth)
        }
    }

    @Test("fitTextScale leva a coluna exatamente à largura útil", arguments: [CGFloat(1240), 1680, 2560, 3440, 5120])
    func fitScaleFillsUsableWidth(window: CGFloat) throws {
        let layout = page(window)
        let note = try #require(layout.fitTextScale(for: .text))
        #expect(abs(layout.noteWidth(scale: note) - layout.available.width) < 0.001)
        for kind in [ItemKind.checklist, .reminder, .contact] {
            let form = try #require(layout.fitTextScale(for: kind))
            #expect(abs(layout.formWidth(scale: form) - layout.available.width) < 0.001, "\(kind)")
        }
    }

    @Test("fitTextScale: valores conhecidos, janela estreita, sem medida e tipos sem coluna de texto")
    func fitScaleEdges() {
        // 1.160 ÷ 719,2 e 1.160 ÷ 638.
        #expect(abs((page(1240).fitTextScale(for: .text) ?? 0) - 1.6129) < 0.0001)
        #expect(abs((page(1240).fitTextScale(for: .checklist) ?? 0) - 1.8182) < 0.0001)
        // Janela estreita: a coluna de 600 já passa dos 500 úteis, o ajuste fica abaixo de 1.
        #expect((ReadingLayout(available: CGSize(width: 500, height: 800)).fitTextScale(for: .text) ?? 2) < 1)
        #expect(layout(0).fitTextScale(for: .text) == 1)
        for kind in [ItemKind.image, .pdf, .sticky, .link, .music, .fileReference] {
            #expect(page(1240).fitTextScale(for: kind) == nil, "\(kind)")
        }
    }

    @Test("PDF: zoom manual usa a largura útil toda, ajustado fica como antes")
    func pdfManualZoomUsesUsableWidth() {
        #expect(page(1240).pdfWidth(isFitted: true) == page(1240).pdfWidth)
        #expect(abs(page(1240).pdfWidth(isFitted: false) - 1160) < 0.001)
        #expect(abs(page(3440).pdfWidth(isFitted: false) - 3360) < 0.001)
        #expect(page(3440).pdfWidth(isFitted: true) == 1400)
        // Janela estreita: nunca menos que os 900 de antes.
        #expect(page(600).pdfWidth(isFitted: false) == 900)
        #expect(layout(0).pdfWidth(isFitted: false) == 900, "sem medida")
    }

    @Test("PDF em duas páginas: o teto sobe para 2 400 pt e uma página continua como antes")
    func pdfTwoPagesWidth() {
        // 3.360 úteis menos 128 de margem: 3.232 passam do teto de uma página (1.400) e do de duas (2.400).
        #expect(page(3440).pdfWidth(isFitted: true, twoPages: false) == 1400)
        #expect(page(3440).pdfWidth(isFitted: true, twoPages: true) == 2400)
        // Entre os tetos: 1.920 úteis menos 128 dão 1.792, que só cabe em duas páginas.
        #expect(page(2000).pdfWidth(isFitted: true, twoPages: false) == 1400)
        #expect(abs(page(2000).pdfWidth(isFitted: true, twoPages: true) - 1792) < 0.001)
        // Abaixo de 1.400 as duas contas coincidem.
        #expect(page(1240).pdfWidth(isFitted: true, twoPages: true) == page(1240).pdfWidth)
        // Zoom manual em duas páginas: a largura útil toda, nunca menos que o ajustado.
        #expect(abs(page(3440).pdfWidth(isFitted: false, twoPages: true) - 3360) < 0.001)
        #expect(abs(page(2000).pdfWidth(isFitted: false, twoPages: true) - 1920) < 0.001)
        // Janela estreita e sem medida: o mínimo de 900 de antes.
        #expect(page(600).pdfWidth(isFitted: true, twoPages: true) == 900)
        #expect(layout(0).pdfWidth(isFitted: true, twoPages: true) == 900, "sem medida")
        // O padrão do parâmetro é uma página.
        #expect(page(3440).pdfWidth(isFitted: true) == page(3440).pdfWidth(isFitted: true, twoPages: false))
    }

    @Test("Livro: uma página até 1.000 pt úteis, duas a partir daí, sem passar da largura útil")
    func bookPages() {
        #expect(!layout(999).bookShowsTwoPages)
        #expect(layout(1000).bookShowsTwoPages)
        #expect(layout(999).bookWidth == 680)
        #expect(layout(500).bookWidth == 500, "janela estreita: a largura útil")
        #expect(layout(1200).bookWidth == 1200)
        #expect(layout(3000).bookWidth == 1360)
        #expect(layout(0).bookWidth == 680, "sem medida")
    }
}
