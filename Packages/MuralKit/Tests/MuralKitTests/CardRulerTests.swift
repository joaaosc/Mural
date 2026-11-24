import Foundation
import Testing

@testable import MuralKit

@Suite("Régua de tamanho dos cartões")
struct CardRulerTests {
    @Test("Todo tipo tem largura de 120 ou 240 e altura de 120, 180 ou 240")
    func everyKindFollowsTheRuler() {
        for kind in ItemKind.allCases {
            let size = BoardLayout.cardSize(for: kind)
            #expect(BoardLayout.rulerWidths.contains(size.width), "largura de \(kind): \(size.width)")
            #expect(BoardLayout.rulerHeights.contains(size.height), "altura de \(kind): \(size.height)")
        }
        let text = BoardLayout.freeTextSize
        #expect(BoardLayout.rulerWidths.contains(text.width) && BoardLayout.rulerHeights.contains(text.height))
    }

    @Test("A foto segue a proporção do arquivo, com o lado maior de 240")
    func photoFollowsTheFileRatio() {
        func photo(_ width: Int, _ height: Int) -> BoardItem {
            BoardItem(
                kind: .image, title: "Foto",
                imageMetadata: ImageMetadata(pixelWidth: width, pixelHeight: height, fileSizeBytes: 1, colorProfile: nil, palette: []))
        }
        let wide = BoardLayout.cardSize(for: photo(1_600, 900))
        #expect(wide.width == 240 && wide.height == 135)
        let tall = BoardLayout.cardSize(for: photo(900, 1_600))
        #expect(tall.height == 240 && tall.width == 135)
        #expect(BoardLayout.size(of: photo(1_200, 1_200)) == (width: 240, height: 240))
        // Tamanho igual ao padrão do arquivo não fica gravado.
        #expect(BoardLayout.normalizedSize(BoardSize(width: 240, height: 135), for: photo(1_600, 900)) == nil)
        #expect(BoardLayout.normalizedSize(BoardSize(width: 240, height: 240), for: photo(1_600, 900)) != nil)
    }

    @Test("Nota, lista, PDF e link usam o quadrado de 240; post-it e pasta, o de 120")
    func paperAndNotes() {
        for kind in [ItemKind.text, .checklist, .pdf, .link] {
            #expect(BoardLayout.cardSize(for: kind) == (width: 240, height: 240))
        }
        for kind in [ItemKind.sticky, .folder] {
            #expect(BoardLayout.cardSize(for: kind) == (width: 120, height: 120))
        }
    }
}
