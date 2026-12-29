import MuralKit
import NumberKit
import SwiftUI

/// As medidas de cada coluna de números, só para ler e copiar: nada entra na tabela.
struct TableTotals: View {
    struct Line: Identifiable {
        let id: Int
        let name: String
        /// Na ordem de `measures`; vazio onde a medida não existe, como o desvio padrão de um número só.
        let values: [String]
        /// Textos, datas e vazios: as medidas não os contam.
        let omitted: Int
    }

    static var measures: [String] {
        [
            String(localized: "Contagem", comment: "Totais de uma coluna: quantos números há"),
            String(localized: "Soma", comment: "Totais de uma coluna"),
            String(localized: "Média (dos números)", comment: "Totais de uma coluna: a média aritmética"),
            String(localized: "Mediana", comment: "Totais de uma coluna"),
            String(localized: "Mínimo"), String(localized: "Máximo"),
            String(localized: "Desvio padrão", comment: "Totais de uma coluna: o da amostra, que divide por n − 1"),
        ]
    }

    /// Calculadas uma vez, ao abrir: são até 100 mil números.
    @State private var lines: [Line]

    init(table: TableSnapshot) { _lines = State(initialValue: Self.lines(of: table)) }

    static func hasNumbers(_ table: TableSnapshot) -> Bool { table.columns.contains { $0.kind == .number } }

    static func lines(of table: TableSnapshot, locale: Locale = .autoupdatingCurrent) -> [Line] {
        table.columns.indices.filter { table.columns[$0].kind == .number }.compactMap { column in
            let numbers = table.rows.compactMap { $0[column].number }
            guard let summary = NumberSummary(numbers) else { return nil }
            let format = table.columns[column].format
            var finer = format
            // A média de 1 e 2 é 1,5 também numa coluna sem casas: arredondada para 2, seria uma conta errada na tela.
            // A tela mostra no máximo 15 casas, e um mural recebido pode pedir tantas que a soma encerraria o app.
            if let decimals = format?.decimals { finer?.decimals = min(decimals, 13) + 2 }
            func shown(_ number: Double?, _ format: TableSnapshot.NumberFormat?) -> String {
                number.map { TableSnapshot.text(.number($0), format: format, locale: locale) } ?? "–"
            }
            return Line(
                id: column, name: table.columnName(column),
                values: [
                    summary.count.formatted(.number.locale(locale)), shown(summary.sum, format), shown(summary.mean, finer),
                    shown(summary.median, finer), shown(summary.minimum, format), shown(summary.maximum, format),
                    shown(summary.standardDeviation, finer),
                ], omitted: table.rows.count - numbers.count)
        }
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("Coluna").gridColumnAlignment(.leading)
                    ForEach(Self.measures, id: \.self) { Text($0) }
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                Divider()
                ForEach(lines) { line in
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.name).lineLimit(1).frame(maxWidth: 220, alignment: .leading)
                            if line.omitted > 0 {
                                Text("\(line.omitted) células sem número", comment: "Totais: células que a conta deixou de fora")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ForEach(line.values.indices, id: \.self) { index in
                            Text(line.values[index])
                                .monospacedDigit()
                                .textSelection(.enabled)
                                .accessibilityLabel("\(Self.measures[index]), \(line.name)")
                                .accessibilityValue(line.values[index])
                        }
                    }
                }
            }
            .fixedSize()
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 820, maxHeight: 420)
        .accessibilityIdentifier("table-totals")
    }
}

#if DEBUG
#Preview("Totais", traits: .fixedLayout(width: 820, height: 200)) {
    TableTotals(table: .measures)
}
#endif
