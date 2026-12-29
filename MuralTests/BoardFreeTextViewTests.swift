import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Caixa do texto livre antigo")
@MainActor
struct BoardFreeTextViewTests {
    @Test("Texto livre antigo e longo cresce visualmente até caber sem alterar o tamanho gravado")
    func legacyLongFreeTextExpandsVisuallyWithoutMutatingModel() {
        let text = String(repeating: "Anotação longa gravada numa versão anterior do Buvard. ", count: 14)
        let savedSize = BoardSize(width: 240, height: 60)
        let freeText = BoardFreeText(text: text, position: .zero, size: savedSize)

        let shown = BoardFreeTextView.displayedSize(for: freeText.text, baseSize: savedSize)

        #expect(shown.width == savedSize.width)
        #expect(shown.height > savedSize.height)
        #expect(
            shown.height
                == min(
                    BoardFreeTextView.fittedHeight(of: freeText.text, width: savedSize.width),
                    BoardLayout.maximumFreeTextSize.height))
        #expect(freeText.size == savedSize)
    }

    @Test("Texto livre que já cabe na caixa gravada mantém exatamente o tamanho salvo")
    func shortFreeTextPreservesSavedSize() {
        let savedSize = BoardSize(width: 240, height: 120)
        let shown = BoardFreeTextView.displayedSize(for: "Nota curta", baseSize: savedSize)
        #expect(shown == savedSize)
    }

    @Test("Texto extremo respeita o teto de altura e não estoura o quadro desenhado")
    func extremeTextCapsAtMaximumHeightAndStaysWithinBounds() throws {
        let text = String(repeating: "Linha muito longa para testar o limite máximo de altura do texto livre.\n", count: 80)
        let narrow = BoardSize(width: 160, height: 60)
        let shown = BoardFreeTextView.displayedSize(for: text, baseSize: narrow)
        #expect(shown.width == narrow.width)
        #expect(shown.height == BoardLayout.maximumFreeTextSize.height)

        let host = NSHostingView(rootView: FreeTextBody(text: text, size: narrow, alignment: .leading))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width <= shown.width + 1)
        #expect(host.fittingSize.height <= shown.height + 1)
    }
}
