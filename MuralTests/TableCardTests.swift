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

    @Test("A fala do gráfico diz o tipo, quantos valores, o maior, o menor e o que ficou de fora")
    func spokenChart() {
        let bars = TableChart.spokenParts(of: .preview, .init(kind: .bar, category: 0, values: [1]))
        #expect(bars.first == "Gráfico de barras" && bars.contains("5 valores") && bars.last == "1 linha sem número")
        #expect(bars.contains { $0.hasPrefix("maior: Maio, ") } && bars.contains { $0.hasPrefix("menor: Março, ") })
        let pie = TableChart.spokenParts(of: .preview, .init(kind: .pie, category: 0, values: [2]))
        #expect(pie.contains("3 valores") && pie.last == "1 linha sem número · 2 valores zero ou negativos")
        #expect(TableChart.spread((0..<100).map(String.init), over: 12).count == 12)
        #expect(TableChart.spread(["a", "b"], over: 12) == ["a", "b"])
        let descriptor = TableChartDescriptor(title: "Vendas", table: .preview, chart: .init(kind: .line, category: 0, values: [1]))
        #expect(descriptor.makeChartDescriptor().series.first?.dataPoints.count == 5)
    }
}
