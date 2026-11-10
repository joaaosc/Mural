import Foundation
import Testing

@testable import Mural

/// Indicador de progresso da pílula de zoom: a porcentagem da nota, os textos de cada tipo e quem pode retirar o valor.
@MainActor
@Suite("Progresso de leitura na pílula")
struct ReadingProgressTests {
    @Test("A nota no alto vale 0 %, no fim 100 % e no meio 50 %")
    func percentAlongTheScroll() {
        // Conteúdo de 3 000 pt numa área de 1 000: o fim está a 2 000 pt do alto.
        #expect(ReadingProgressValue.scrollPercent(offset: 0, contentHeight: 3000, viewportHeight: 1000) == 0)
        #expect(ReadingProgressValue.scrollPercent(offset: 1000, contentHeight: 3000, viewportHeight: 1000) == 50)
        #expect(ReadingProgressValue.scrollPercent(offset: 2000, contentHeight: 3000, viewportHeight: 1000) == 100)
        #expect(ReadingProgressValue.scrollPercent(offset: 760, contentHeight: 3000, viewportHeight: 1000) == 38)
    }

    @Test("A rolagem além das pontas (elástico) não passa de 0 nem de 100")
    func percentIsClamped() {
        #expect(ReadingProgressValue.scrollPercent(offset: -80, contentHeight: 3000, viewportHeight: 1000) == 0)
        #expect(ReadingProgressValue.scrollPercent(offset: 2600, contentHeight: 3000, viewportHeight: 1000) == 100)
    }

    @Test("Os recuos da área segura entram na conta, como na restauração da posição")
    func percentUsesTheInsets() {
        // Recuo de 100 em cima: o alto da rolagem é -100; de 40 embaixo: o fim é 3000 − 1000 + 40.
        #expect(
            ReadingProgressValue.scrollPercent(offset: -100, contentHeight: 3000, viewportHeight: 1000, insetTop: 100, insetBottom: 40)
                == 0)
        #expect(
            ReadingProgressValue.scrollPercent(offset: 2040, contentHeight: 3000, viewportHeight: 1000, insetTop: 100, insetBottom: 40)
                == 100)
    }

    @Test("Texto que cabe inteiro na área vale 100 %; sem medida ainda, nada")
    func shortAndUnmeasuredContent() {
        #expect(ReadingProgressValue.scrollPercent(offset: 0, contentHeight: 600, viewportHeight: 1000) == 100)
        #expect(ReadingProgressValue.scrollPercent(offset: 0, contentHeight: 0, viewportHeight: 0) == nil)
        #expect(ReadingProgressValue.scrollPercent(offset: 0, contentHeight: 3000, viewportHeight: 0) == nil)
        #expect(ReadingProgressValue.scrollPercent(offset: .nan, contentHeight: 3000, viewportHeight: 1000) == nil)
        #expect(ReadingProgressValue.scrollPercent(offset: 0, contentHeight: .infinity, viewportHeight: 1000) == nil)
    }

    @Test("PDF: \"página 4 de 690\", e a largura reservada é a da última página")
    func pdfTexts() {
        let value = ReadingProgressValue.page(4, pages: 690)
        #expect(value.text == "página 4 de 690")
        #expect(value.spokenLabel == "Página 4 de 690")
        #expect(value.sizingText == "página 690 de 690")
        #expect(value.accessibilityID == "detail-reading-progress")
    }

    @Test("Livro: o rótulo falado é o do rodapé que o leitor tinha, e o id também")
    func bookTexts() {
        let value = ReadingProgressValue.book(chapter: 3, chapters: 12, page: 4, pages: 31)
        #expect(value.spokenLabel == "Capítulo 3 de 12 · página 4 de 31")
        #expect(value.text == "Cap. 3 de 12 · pág. 4 de 31")
        #expect(value.sizingText == "Cap. 12 de 12 · pág. 31 de 31")
        #expect(value.accessibilityID == "book-page-indicator")
    }

    @Test("Nota: a porcentagem aparece com o sinal e é falada por extenso")
    func noteTexts() {
        let value = ReadingProgressValue.percent(38)
        #expect(value.text.contains("38"))
        #expect(value.text.contains("%"))
        #expect(value.spokenLabel == "38 por cento lido")
        #expect(value.sizingText.contains("100"))
    }

    @Test("O menu Aa vale na nota e no livro, não no PDF; o papel, só no livro")
    func comfortMenuAvailability() {
        #expect(ReadingProgressValue.page(1, pages: 9).showsComfortMenu == false)
        #expect(ReadingProgressValue.percent(10).showsComfortMenu)
        #expect(ReadingProgressValue.book(chapter: 1, chapters: 2, page: 1, pages: 3).showsComfortMenu)
        #expect(ReadingProgressValue.percent(10).appliesPaper == false)
        #expect(ReadingProgressValue.book(chapter: 1, chapters: 2, page: 1, pages: 3).appliesPaper)
    }

    @Test("Só o dono retira o valor: a página que sai depois da nova não apaga o dela")
    func onlyTheOwnerWithdraws() {
        let progress = ReadingProgress()
        let oldPage = UUID()
        let newPage = UUID()
        progress.publish(.percent(20), owner: oldPage)
        progress.publish(.page(2, pages: 10), owner: newPage)
        progress.withdraw(owner: oldPage)
        #expect(progress.value == .page(2, pages: 10))
        progress.withdraw(owner: newPage)
        #expect(progress.value == nil)
    }
}
