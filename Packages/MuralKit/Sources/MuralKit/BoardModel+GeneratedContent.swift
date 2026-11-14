import Foundation

extension BoardModel {
    /// Prepara a nota antes de inserir qualquer cartão para não guardar um resultado pela metade.
    @discardableResult
    public func commit(_ prepared: PreparedImport, accompanyingText text: String) -> [BoardItem] {
        guard !isReadOnly, !isPersistenceSuspended, prepared.failures.isEmpty, !prepared.items.isEmpty,
            let note = try? importer.importText(text, as: .text)
        else {
            discard(prepared)
            return []
        }
        return commit(PreparedImport(items: prepared.items + [note], failures: []))
    }
}
