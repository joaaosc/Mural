import Foundation

/// Uma alteração de cartões e textos livres, guardada como o antes e o depois só do que ela tocou, para desfazer e refazer.
///
/// Não é uma cópia do mural inteiro: desfazer (`BoardModel.revert(_:)`) volta só os campos que a alteração mudou e que continuam
/// como ela os deixou. Uma mudança chegada do iCloud, ou feita depois, em outro cartão ou em outro campo do mesmo cartão continua
/// valendo, e um cartão mexido de novo depois fica onde a pessoa o deixou.
public struct BoardEdit: Equatable, Sendable {
    /// Um valor e o lugar dele na lista do mural (a ordem da lista é quem fica por cima no mural).
    struct Placed<Value: Equatable & Sendable>: Equatable, Sendable {
        var value: Value
        var index: Int
    }

    /// Os cartões e textos citados num instante: os presentes, com o lugar na lista; os ausentes ficam só nos ids.
    public struct Snapshot: Equatable, Sendable {
        public let itemIDs: Set<UUID>
        public let freeTextIDs: Set<UUID>
        var items: [UUID: Placed<BoardItem>]
        var freeTexts: [UUID: Placed<BoardFreeText>]

        init(board: Board, itemIDs: Set<UUID>, freeTextIDs: Set<UUID>) {
            self.itemIDs = itemIDs
            self.freeTextIDs = freeTextIDs
            var items: [UUID: Placed<BoardItem>] = [:]
            if !itemIDs.isEmpty {
                for (index, item) in board.items.enumerated() where itemIDs.contains(item.id) {
                    items[item.id] = Placed(value: item, index: index)
                }
            }
            var freeTexts: [UUID: Placed<BoardFreeText>] = [:]
            if !freeTextIDs.isEmpty {
                for (index, freeText) in board.freeTexts.enumerated() where freeTextIDs.contains(freeText.id) {
                    freeTexts[freeText.id] = Placed(value: freeText, index: index)
                }
            }
            self.items = items
            self.freeTexts = freeTexts
        }

        /// Cartões e textos que ainda não existem: o "antes" de uma criação.
        public static func absent(itemIDs: Set<UUID> = [], freeTextIDs: Set<UUID> = []) -> Snapshot {
            Snapshot(board: Board(), itemIDs: itemIDs, freeTextIDs: freeTextIDs)
        }

        /// O cartão como estava neste instante; `nil` se não existia.
        public func item(id: UUID) -> BoardItem? { items[id]?.value }

        /// O texto livre como estava neste instante; `nil` se não existia.
        public func freeText(id: UUID) -> BoardFreeText? { freeTexts[id]?.value }
    }

    public let before: Snapshot
    public let after: Snapshot

    init(before: Snapshot, after: Snapshot) {
        self.before = before
        self.after = after
    }

    /// A alteração criou ou apagou algum cartão ou texto, em vez de só mudar campos.
    public var changesPresence: Bool {
        Set(before.items.keys) != Set(after.items.keys) || Set(before.freeTexts.keys) != Set(after.freeTexts.keys)
    }

    /// Os arquivos dos cartões citados, antes e depois: o que precisa ficar no disco enquanto der para desfazer.
    ///
    /// São só os de `Items/` (`BoardItem.assetFileNames`). As prévias de link, as capas de música e as fotos de contato ficam em
    /// `Previews/`, são deste Mac e não vão na cópia: a varredura delas (`LinkPreviewFiles.sweep`) só apaga o que nenhum cartão usa
    /// há mais de 10 minutos, e um cartão que volta sem a prévia ou a capa a pede de novo. A foto de um contato que volta depois
    /// disso fica de fora, e o cartão mostra as iniciais.
    public var fileNames: Set<String> {
        var names = Set<String>()
        for placed in before.items.values { names.formUnion(placed.value.assetFileNames) }
        for placed in after.items.values { names.formUnion(placed.value.assetFileNames) }
        return names
    }
}

extension BoardModel {
    /// O estado atual destes cartões e textos livres, para comparar depois de uma alteração (`edit(since:)`).
    /// Com `includingContents`, uma pasta leva junto tudo que há nela, em qualquer nível: é o que apagar uma pasta remove.
    public func snapshot(
        itemIDs: Set<UUID>, freeTextIDs: Set<UUID> = [], includingContents: Bool = false
    ) -> BoardEdit.Snapshot {
        var ids = itemIDs
        if includingContents {
            for id in itemIDs where item(id: id)?.kind == .folder {
                ids.formUnion(board.descendants(of: id).map(\.id))
            }
        }
        return BoardEdit.Snapshot(board: board, itemIDs: ids, freeTextIDs: freeTextIDs)
    }

    /// O que mudou nos cartões e textos de `before` desde aquele instante.
    /// - Returns: `nil` se nada mudou neles.
    public func edit(since before: BoardEdit.Snapshot) -> BoardEdit? {
        let after = BoardEdit.Snapshot(board: board, itemIDs: before.itemIDs, freeTextIDs: before.freeTextIDs)
        guard after != before else { return nil }
        return BoardEdit(before: before, after: after)
    }

    /// Desfaz a alteração no mural atual: devolve o "antes" só no que ainda está como o "depois" deixou.
    ///
    /// - Cartão criado pela alteração sai (uma pasta leva o que há nela); os arquivos entram na mesma fila de remoção de `delete`.
    /// - Cartão apagado volta com o mesmo id, no mesmo lugar da lista, se ainda não voltou. Se a pasta dele sumiu, ele fica solto
    ///   no mural, na posição que tinha.
    /// - Cartão alterado volta cada campo (posição, tamanho, pasta, lugar na pasta, cor, nome, legenda) que ainda está como a
    ///   alteração o deixou, e volta ao lugar antigo da lista se ela o levou para cima e ele continua no lugar em que ela o deixou.
    ///   Trocar de pasta só vale se a pasta ainda aceita o cartão (as mesmas regras de `Board.moveIntoFolder`).
    /// - Textos livres seguem as mesmas regras, com posição, tamanho e texto.
    ///
    /// O desfazer de cartões com arquivo exige `persistence: .deferred`: só a remoção adiada espera os arquivos segurados
    /// (`setHeldFiles`); no modo imediato, apagar remove o arquivo na hora e desfazer devolveria o cartão sem ele.
    ///
    /// - Returns: a alteração inversa (refazer), ou `nil` se nada pôde voltar, se o mural é só para ver (`isReadOnly`, com aviso
    ///   em `lastError`) ou se a persistência está suspensa.
    @discardableResult
    public func revert(_ edit: BoardEdit) -> BoardEdit? {
        guard !isReadOnly else { return refuseEdit(nil) }
        guard !isPersistenceSuspended else { return nil }
        let original = board
        var candidate = board
        let removed = Self.revertItems(edit, in: &candidate)
        Self.revertFreeTexts(edit, in: &candidate)
        candidate.formatVersion = candidate.requiredFormatVersion
        guard candidate != original else { return nil }

        let itemIDs = edit.before.itemIDs.union(removed.map(\.id))
        let inverse = BoardEdit(
            before: BoardEdit.Snapshot(board: original, itemIDs: itemIDs, freeTextIDs: edit.before.freeTextIDs),
            after: BoardEdit.Snapshot(board: candidate, itemIDs: itemIDs, freeTextIDs: edit.before.freeTextIDs))
        board = candidate
        let saved = persist()
        var names = Set<String>()
        for item in removed { names.formUnion(item.assetFileNames) }
        releaseFiles(named: Array(names), saved: saved)
        return inverse
    }

    /// Cartões: tira os criados, devolve os apagados e volta os campos. Devolve o que saiu do mural.
    private static func revertItems(_ edit: BoardEdit, in board: inout Board) -> [BoardItem] {
        var indexByID: [UUID: Int] = [:]
        for (index, item) in board.items.enumerated() { indexByID[item.id] = index }
        var removing: [UUID] = []
        var reinserted: [UUID] = []
        // Quem vai para um lugar da lista: os apagados que voltam e os que a alteração levou para cima.
        var placing: [(item: BoardItem, index: Int)] = []
        var parentChanges: [ParentChange] = []

        for id in edit.before.itemIDs {
            let target = edit.before.items[id]
            let made = edit.after.items[id]
            switch (target, made, indexByID[id]) {
            case (nil, .some, .some):
                removing.append(id)
            case (.some(let target), nil, nil):
                placing.append((target.value, target.index))
                reinserted.append(id)
            case (.some(let target), .some(let made), .some(let index)):
                var item = board.items[index]
                restoreFields(of: &item, made: made.value, target: target.value)
                if target.value.parentID != made.value.parentID, item.parentID == made.value.parentID {
                    let place = item.folderPosition == made.value.folderPosition ? target.value.folderPosition : nil
                    parentChanges.append(ParentChange(id: id, parentID: target.value.parentID, folderPosition: place))
                }
                board.items[index] = item
                // Como os campos: só volta ao lugar antigo da lista se continua no lugar em que a alteração o deixou.
                if target.index != made.index, index == made.index { placing.append((item, target.index)) }
            default:
                continue
            }
        }

        var removed: [BoardItem] = []
        for id in removing {
            removed.append(contentsOf: board.remove(id: id))
        }
        let placingIDs = Set(placing.map(\.item.id))
        if !placingIDs.isEmpty {
            // O valor atual de quem só muda de lugar (os campos já voltaram); os que voltam do apagado entram como eram.
            let current = Dictionary(
                board.items.filter { placingIDs.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            board.items.removeAll { placingIDs.contains($0.id) }
            for entry in placing.sorted(by: { $0.index < $1.index }) {
                let item = current[entry.item.id] ?? entry.item
                board.items.insert(item, at: min(entry.index, board.items.count))
            }
        }
        for change in parentChanges {
            restoreParent(change, in: &board)
        }
        detachOrphans(reinserted, in: &board)
        return removed
    }

    /// Volta o campo que a alteração mudou e que ainda está como ela deixou. A pasta (`parentID`) volta à parte, com as regras dela.
    private static func restoreFields(of item: inout BoardItem, made: BoardItem, target: BoardItem) {
        restore(\.position, of: &item, made: made, target: target)
        restore(\.size, of: &item, made: made, target: target)
        restore(\.colorTag, of: &item, made: made, target: target)
        restore(\.title, of: &item, made: made, target: target)
        restore(\.caption, of: &item, made: made, target: target)
        // Só o lugar livre num post-it que continua na mesma pasta; trocar de pasta cuida dele em `restoreParent`.
        if target.parentID == made.parentID {
            restore(\.folderPosition, of: &item, made: made, target: target)
        }
    }

    private static func restore<Root, Value: Equatable>(
        _ field: WritableKeyPath<Root, Value>, of value: inout Root, made: Root, target: Root
    ) {
        guard target[keyPath: field] != made[keyPath: field], value[keyPath: field] == made[keyPath: field] else { return }
        value[keyPath: field] = target[keyPath: field]
    }

    /// Devolve o cartão à pasta (ou ao mural) de antes, com o lugar livre que um post-it tinha nela. Uma pasta que sumiu, que não
    /// é mais pasta ou que passaria do limite de níveis recusa o cartão, que fica onde está.
    private static func restoreParent(_ change: ParentChange, in board: inout Board) {
        guard let index = board.items.firstIndex(where: { $0.id == change.id }) else { return }
        if let parentID = change.parentID {
            guard board.moveIntoFolder(id: change.id, folderID: parentID) else { return }
        } else {
            board.items[index].parentID = nil
        }
        board.items[index].folderPosition = change.folderPosition
    }

    /// A volta de um cartão à pasta de antes: o pai e o lugar livre nele (`nil` quando o lugar mudou depois da alteração).
    private struct ParentChange {
        var id: UUID
        var parentID: UUID?
        var folderPosition: BoardPoint?
    }

    /// Cartão que voltou do apagado para dentro de uma pasta que já não existe (ou não o aceita mais): fica solto no mural.
    /// Vai do mais alto ao mais fundo, para uma pasta que voltou receber de volta o que havia nela.
    private static func detachOrphans(_ ids: [UUID], in board: inout Board) {
        guard !ids.isEmpty else { return }
        let ordered = ids.sorted { board.depth(of: $0) < board.depth(of: $1) }
        for id in ordered {
            let itemsByID = Dictionary(board.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard let index = board.items.firstIndex(where: { $0.id == id }),
                !Board.hasValidParentChain(board.items[index], in: itemsByID)
            else { continue }
            board.items[index].parentID = nil
            board.items[index].folderPosition = nil
        }
    }

    /// Textos livres: tira os criados, devolve os apagados e volta posição, tamanho e texto.
    private static func revertFreeTexts(_ edit: BoardEdit, in board: inout Board) {
        guard !edit.before.freeTextIDs.isEmpty else { return }
        var removing = Set<UUID>()
        var placing: [(freeText: BoardFreeText, index: Int)] = []
        for id in edit.before.freeTextIDs {
            let target = edit.before.freeTexts[id]
            let made = edit.after.freeTexts[id]
            let index = board.freeTexts.firstIndex { $0.id == id }
            switch (target, made, index) {
            case (nil, .some, .some):
                removing.insert(id)
            case (.some(let target), nil, nil):
                placing.append((target.value, target.index))
            case (.some(let target), .some(let made), .some(let index)):
                var freeText = board.freeTexts[index]
                restore(\.position, of: &freeText, made: made.value, target: target.value)
                restore(\.size, of: &freeText, made: made.value, target: target.value)
                restore(\.text, of: &freeText, made: made.value, target: target.value)
                board.freeTexts[index] = freeText
            default:
                continue
            }
        }
        board.freeTexts.removeAll { removing.contains($0.id) }
        for entry in placing.sorted(by: { $0.index < $1.index }) {
            board.freeTexts.insert(entry.freeText, at: min(entry.index, board.freeTexts.count))
        }
    }
}
