import Foundation

@MainActor
extension BoardModel {
    /// Todos os cartões de referência a arquivo do mural, de qualquer nível.
    public var fileReferenceItems: [BoardItem] { board.items.filter { $0.kind == .fileReference } }

    /// Cria um cartão de referência para cada alvo e grava uma vez ao final, se criou algo. O título do cartão é o nome do alvo.
    /// - Returns: os cartões criados, na ordem do lote.
    @discardableResult
    public func addFileReferences(
        _ references: [FileReferenceInfo], into parentID: UUID? = nil, at anchor: BoardPoint? = nil
    ) -> [BoardItem] {
        guard !isReadOnly else { return refuseEdit([]) }
        let now = Date.now
        let pending = references.enumerated().map { index, reference in
            BoardItem(
                kind: .fileReference, title: reference.displayName, createdAt: now.addingTimeInterval(Double(index) * 0.001),
                parentID: parentID, fileReference: reference)
        }
        let created = insertBatch(pending, anchor: anchor)
        if !created.isEmpty { persist() }
        return created
    }

    /// Troca o que o cartão guarda do alvo pelo que `FileReferenceResolver` releu (nome, tamanho, tipo, caminho, marcador renovado);
    /// o título acompanha o nome quando ainda era o nome antigo.
    /// Num mural só para ver (`isReadOnly`) muda só a parte local deste Mac (marcador, caminho e "não encontrado", como em
    /// `markFileReferenceMissing`): nome, tamanho e tipo vão para as outras pessoas e ficam como estão.
    /// - Returns: `false`, sem gravar, se o cartão não é uma referência ou nada mudou.
    @discardableResult
    public func refreshFileReference(itemID: UUID, with reference: FileReferenceInfo) -> Bool {
        guard var item = item(id: itemID), item.kind == .fileReference, let current = item.fileReference else { return false }
        var updated = reference
        if isReadOnly {
            updated = current
            updated.bookmark = reference.bookmark
            updated.path = reference.path
            updated.isMissing = reference.isMissing
        } else if item.title == current.displayName {
            item.title = reference.displayName
        }
        guard updated != current else { return false }
        item.fileReference = updated
        board.update(item)
        persist()
        return true
    }

    /// Marca o alvo como não encontrado neste Mac, mantendo o último estado conhecido.
    ///
    /// Vale mesmo num mural só para ver: o estado é deste Mac (`SharedFieldPolicy`) e não muda o que as outras pessoas veem.
    /// - Returns: `false`, sem gravar, se o cartão não é uma referência ou já estava marcado.
    @discardableResult
    public func markFileReferenceMissing(itemID: UUID) -> Bool {
        guard var item = item(id: itemID), item.kind == .fileReference, var reference = item.fileReference, !reference.isMissing
        else { return false }
        reference.isMissing = true
        item.fileReference = reference
        board.update(item)
        persist()
        return true
    }
}
