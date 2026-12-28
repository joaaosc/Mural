import AppKit
import MuralKit
import SwiftUI

/// Cartão de tabela: o título, o começo da tabela que cabe inteiro no quadro e o tamanho total dela. Nenhuma linha sai pela metade,
/// e a contagem embaixo diz quanto há além do que se vê.
struct TableCard: View {
    let title: String
    let table: TableSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if !shownTitle.isEmpty {
                Text(shownTitle)
                    .font(CardType.title)
                    .lineLimit(1)
            }
            if let chart = table.shownChart {
                TableChart(table: table, chart: chart)
            } else {
                grid
            }
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shownTitle)
    }

    private var shownTitle: String { table.shownChart?.title ?? title }

    @ViewBuilder
    private var grid: some View {
        GeometryReader { proxy in
            TableCardGrid(table: table, extent: Self.extent(of: table, in: proxy.size))
        }
        Text(Self.sizeParts(of: table).joined(separator: " · "))
            .font(CardType.caption)
            .foregroundStyle(Theme.cardMetadata)
            .lineLimit(1)
    }

    static let rowHeight: CGFloat = 18
    private static let minimumColumnWidth: CGFloat = 68
    /// A largura em que um nome ou um valor em moeda costuma caber sem corte.
    private static let comfortableColumnWidth: CGFloat = 120
    private static let spacing: CGFloat = 6

    /// Quantas linhas (sem contar a dos nomes) e colunas cabem inteiras.
    static func extent(of table: TableSnapshot, in size: CGSize) -> (rows: Int, columns: Int) {
        let lines = max(0, Int(size.height / rowHeight)) - (table.hasColumnNames ? 1 : 0)
        return (min(table.rows.count, max(0, lines)), min(table.columns.count, max(1, Int(size.width / minimumColumnWidth))))
    }

    /// O menor cartão que mostra a tabela inteira, com folga para os textos; uma tabela enorme para no maior tamanho do mural.
    static func fittedSize(title: String, table: TableSnapshot) -> BoardSize {
        let lines = table.rows.count + (table.hasColumnNames ? 1 : 0)
        let around = NSHostingView(
            rootView: VStack(alignment: .leading, spacing: spacing) {
                if !title.isEmpty { Text(title).font(CardType.title).lineLimit(1) }
                Color.clear.frame(height: 0)
                Text(verbatim: "0").font(CardType.caption)
            }
            .padding(10)
        ).fittingSize.height
        let wanted = BoardSize(
            width: CGFloat(table.columns.count) * comfortableColumnWidth, height: (around + CGFloat(lines) * rowHeight).rounded(.up))
        let limits = (BoardLayout.minimumTableSize, BoardLayout.maximumTableSize)
        return BoardSize(
            width: min(max(wanted.width, limits.0.width), limits.1.width),
            height: min(max(wanted.height, limits.0.height), limits.1.height))
    }

    /// "7 linhas" e "5 colunas": o mesmo texto no cartão, na página e na fala.
    static func sizeParts(of table: TableSnapshot) -> [String] {
        [
            String(localized: "\(table.rows.count) linhas", comment: "Tamanho de uma tabela; o valor é a contagem de linhas"),
            String(localized: "\(table.columns.count) colunas", comment: "Tamanho de uma tabela; o valor é a contagem de colunas"),
        ]
    }
}

/// As primeiras linhas e colunas, com os números alinhados à direita.
private struct TableCardGrid: View {
    let table: TableSnapshot
    let extent: (rows: Int, columns: Int)

    var body: some View {
        VStack(spacing: 0) {
            if table.hasColumnNames {
                row { table.columns[$0].name }
                    .fontWeight(.semibold)
                    .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.22)).frame(height: 1) }
            }
            ForEach(0..<extent.rows, id: \.self) { line in
                row { table.text(row: line, column: $0) }
            }
        }
        .font(CardType.caption.monospacedDigit())
    }

    private func row(_ text: @escaping (Int) -> String) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<extent.columns, id: \.self) { column in
                Text(text(column))
                    .lineLimit(1)
                    // Um número cortado parece outro número: ele encolhe antes.
                    .minimumScaleFactor(table.columns[column].kind == .number ? 0.7 : 1)
                    .frame(maxWidth: .infinity, alignment: table.columns[column].kind == .number ? .trailing : .leading)
            }
        }
        .frame(height: TableCard.rowHeight)
    }
}

#if DEBUG
extension TableSnapshot {
    /// Tabela pequena das prévias e dos testes de desenho.
    /// Duas medidas com margem de erro, para o gráfico completo.
    static let measures = TableSnapshot(
        columns: [
            .init(name: "Amostra"), .init(name: "Tempo (s)", kind: .number), .init(name: "Altura", kind: .number),
            .init(name: "Largura", kind: .number), .init(name: "Erro", kind: .number),
        ],
        rows: (1...8).map { row in
            let x = Double(row)
            return [.text("A\(row)"), .number(x), .number(2 * x + (row.isMultiple(of: 2) ? 1.2 : 0.4)), .number(14 - x), .number(0.6)]
        })

    static let preview = TableSnapshot(
        columns: [
            Column(name: "Mês"),
            Column(name: "Valor", kind: .number, format: .init(style: .currency, decimals: 2, usesGrouping: true, currencyCode: "BRL")),
            Column(name: "Variação", kind: .number, format: .init(style: .percent, decimals: 1)),
        ],
        rows: [
            [.text("Janeiro"), .number(1234.56), .number(0.235)], [.text("Fevereiro"), .number(2345.6), .number(0.173)],
            [.text("Março"), .number(987.65), .number(-0.342)], [.text("Abril"), .empty, .number(-1)],
            [.text("Maio"), .number(10_500), .text("#DIV/0!")], [.text("Junho"), .number(8_120.4), .number(0.08)],
        ])
}

#Preview("Tabela como gráfico", traits: .fixedLayout(width: 280, height: 280)) {
    var table = TableSnapshot.preview
    table.chart = .init(kind: .bar, category: 0, values: [1], unit: "R$")
    table.showsChart = true
    return TableCard(title: "Vendas de 2026", table: table)
        .frame(width: 240, height: 240)
        .padding(20)
}

#Preview("Tabela", traits: .fixedLayout(width: 280, height: 280)) {
    TableCard(title: "Vendas de 2026", table: .preview)
        .frame(width: 240, height: 240)
        .padding(20)
}
#endif
