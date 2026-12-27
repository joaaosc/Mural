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

    private func table(rows: Int, columns: Int) -> TableSnapshot {
        TableSnapshot(
            columns: (0..<columns).map { .init(name: "Coluna \($0)", kind: .number) },
            rows: (0..<rows).map { row in (0..<columns).map { .number(Double(row * $0) / 7) } })
    }

    /// Quantas linhas e colunas aparecem num cartão deste tamanho, descontado o que fica em volta delas.
    private func shown(_ table: TableSnapshot, in size: BoardSize) -> (rows: Int, columns: Int) {
        // Margens, título, contagem e os dois espaços: 10 + 17 + 6 + 6 + 14 + 10.
        TableCard.extent(of: table, in: CGSize(width: size.width - 20, height: size.height - 63))
    }

    @Test("Cartão maior mostra mais células; ajustar à tabela mostra todas, sem passar do maior tamanho")
    func largerCardShowsMore() {
        let report = table(rows: 25, columns: 6)
        let small = shown(report, in: BoardLayout.tablePresetSizes[0])
        let large = shown(report, in: BoardLayout.tablePresetSizes[2])
        #expect(small.rows < 10 && small.columns == 3)
        #expect(large.rows > 2 * small.rows && large.columns == 6)
        let fitted = TableCard.fittedSize(title: "Vendas", table: report)
        let all = shown(report, in: fitted)
        #expect(all.rows == 25 && all.columns == 6, "\(fitted)")
        #expect(fitted.width < BoardLayout.maximumTableSize.width && fitted.height < BoardLayout.maximumTableSize.height)
        #expect(TableCard.fittedSize(title: "", table: table(rows: 1, columns: 1)) == BoardLayout.minimumTableSize)
    }

    @Test("Tabela gigantesca para no maior tamanho e o cartão não desenha mais que umas centenas de células")
    func hugeTableIsBounded() {
        let huge = table(rows: 2_000, columns: 50)
        #expect(TableCard.fittedSize(title: "Tudo", table: huge) == BoardLayout.maximumTableSize)
        let extent = shown(huge, in: BoardLayout.maximumTableSize)
        #expect(extent.rows >= 30 && extent.columns >= 12 && extent.rows * extent.columns < 600, "\(extent)")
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
