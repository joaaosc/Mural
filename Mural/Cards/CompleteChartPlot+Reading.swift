import Charts
import MuralKit
import SwiftUI

/// O que está sob o ponteiro: a linha inteira da tabela, a faixa do histograma ou o ponto mais próximo da dispersão.
extension CompleteChartPlot {
    func reading(at point: CGPoint, proxy: ChartProxy) -> ChartReading? {
        if chart.kind == .histogram {
            guard let x = proxy.value(atX: point.x, as: Double.self), let bin = data.bins.first(where: { x >= $0.lower && x < $0.upper }),
                let center = proxy.position(forX: (bin.lower + bin.upper) / 2)
            else { return nil }
            return ChartReading(title: CompleteChart.binText(bin), lines: [.init(id: 0, text: bin.count.formatted())], x: center)
        }
        if chart.kind == .scatter { return nearestPoint(to: point, proxy: proxy) }
        let row: TableSnapshot.SeriesPoint?
        let x: CGFloat?
        if table.usesDates(chart) {
            guard let day = proxy.value(atX: point.x, as: Date.self) else { return nil }
            row = data.categories.min { abs($0.day.timeIntervalSince(day)) < abs($1.day.timeIntervalSince(day)) }
            x = row.flatMap { proxy.position(forX: $0.day) }
        } else {
            guard let key = proxy.value(atX: point.x, as: String.self) else { return nil }
            row = data.categories.first { $0.key == key }
            x = proxy.position(forX: key)
        }
        guard let row, let x else { return nil }
        let lines = data.series.enumerated().compactMap { index, series in
            series.points.first { $0.id == row.id }.map { ChartReading.Line(id: index, text: text(of: $0)) }
        }
        return ChartReading(title: row.label, lines: lines, x: x)
    }

    private func nearestPoint(to pointer: CGPoint, proxy: ChartProxy) -> ChartReading? {
        let reach: CGFloat = 24
        // Só os pontos perto do ponteiro no eixo X: com milhares deles, pedir o lugar de cada um a cada movimento engasga.
        guard let left = proxy.value(atX: pointer.x - reach, as: Double.self),
            let right = proxy.value(atX: pointer.x + reach, as: Double.self)
        else { return nil }
        var best: (distance: CGFloat, reading: ChartReading)?
        for (index, series) in data.series.enumerated() {
            for point in series.points where point.x >= left && point.x <= right {
                guard let x = proxy.position(forX: point.x), let y = proxy.position(forY: point.value) else { continue }
                let distance = hypot(x - pointer.x, y - pointer.y)
                guard distance < min(reach, best?.distance ?? .infinity) else { continue }
                let title = chart.category.map { "\(table.columnName($0)): \(point.label)" } ?? point.label
                best = (distance, ChartReading(title: title, lines: [.init(id: index, text: text(of: point))], x: x, y: y))
            }
        }
        return best?.reading
    }

    private func text(of point: TableSnapshot.SeriesPoint) -> String {
        let value = CompleteChart.valueText(point, table: table, chart: chart)
        return data.series.count > 1 ? "\(table.columnName(point.column)): \(value)" : value
    }
}
