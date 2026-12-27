import Accessibility
import CoreGraphics
import MuralKit
import Testing

@testable import Mural

/// O começo da tabela que o cartão mostra: só linhas e colunas inteiras, nunca além do que existe.
@Suite("Cartão de tabela")
@MainActor
struct TableCardTests {
    @Test("Mostra só o que cabe inteiro e desconta a linha dos nomes")
    func extentFitsWholeLines() {
        let named = TableCard.extent(of: .preview, in: CGSize(width: 220, height: TableCard.rowHeight * 5 - 1))
        #expect(named.rows == 3 && named.columns == 3)
        var unnamed = TableSnapshot.preview
        for column in unnamed.columns.indices { unnamed.columns[column].name = "" }
        #expect(TableCard.extent(of: unnamed, in: CGSize(width: 220, height: TableCard.rowHeight * 5 - 1)).rows == 4)
        let large = TableCard.extent(of: .preview, in: CGSize(width: 2_000, height: 2_000))
        #expect(large.rows == 6 && large.columns == 3)
        let tiny = TableCard.extent(of: .preview, in: .zero)
        #expect(tiny.rows == 0 && tiny.columns == 1)
    }
}
