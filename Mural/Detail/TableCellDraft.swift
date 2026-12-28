import Foundation
import MuralKit

/// O que está sob o cursor numa tabela criada no mural e ainda não virou valor da célula.
struct TableCellDraft: Equatable {
    /// Uma célula, ou o nome da coluna (`row` nil).
    struct Place: Hashable {
        var row: Int?
        var column: Int

        func text(in table: TableSnapshot) -> String {
            row.map { table.text(row: $0, column: column) } ?? table.columns[column].name
        }

        func label(in table: TableSnapshot) -> String {
            guard let row else {
                return String(
                    localized: "Nome da coluna \(TableSnapshot.letters(column))",
                    comment: "Rótulo do campo com o nome de uma coluna; o valor é a letra dela")
            }
            return String(
                localized: "\(table.columnName(column)), linha \(row + 1)",
                comment: "Rótulo de uma célula de tabela: o nome da coluna e o número da linha")
        }

        /// O lugar ainda existe: a tabela pode ter encolhido por baixo (desfazer, iCloud).
        func exists(in table: TableSnapshot) -> Bool {
            table.columns.indices.contains(column) && row.map(table.rows.indices.contains) != false
        }
    }

    var place: Place
    var text: String
}
