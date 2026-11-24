import Foundation

/// Uma alteração de cartões, textos livres, traços de tinta e ligações entre cartões, guardada como o antes e o depois só do que
/// ela tocou, para desfazer e refazer.
///
/// Não é uma cópia do mural inteiro: desfazer (`BoardModel.revert(_:)`) volta só os campos que a alteração mudou e que continuam
/// como ela os deixou. Uma mudança chegada do iCloud, ou feita depois, em outro cartão ou em outro campo do mesmo cartão continua
/// valendo, e um cartão mexido de novo depois fica onde a pessoa o deixou.
///
/// As ligações dos cartões citados entram sozinhas no instante (`BoardModel.snapshot`): apagar um cartão leva as ligações dele, e
/// desfazer devolve as duas coisas sem quem chama precisar lembrar delas.
public struct BoardEdit: Equatable, Sendable {
    /// Um valor e o lugar dele na lista do mural (a ordem da lista é quem fica por cima no mural).
    struct Placed<Value: Equatable & Sendable>: Equatable, Sendable {
        var value: Value
        var index: Int
    }

    /// Os cartões, textos, traços e ligações citados num instante: os presentes, com o lugar na lista; os ausentes ficam só nos
    /// ids.
    public struct Snapshot: Equatable, Sendable {
        public let itemIDs: Set<UUID>
        public let freeTextIDs: Set<UUID>
        public let strokeIDs: Set<UUID>
        public let connectorIDs: Set<UUID>
        public let diagramIDs: Set<UUID>
        var items: [UUID: Placed<BoardItem>]
        var freeTexts: [UUID: Placed<BoardFreeText>]
        var strokes: [UUID: Placed<InkStroke>]
        var connectors: [UUID: Placed<BoardConnector>]
        var diagrams: [UUID: Placed<BoardDiagram>]

        init(
            board: Board, itemIDs: Set<UUID>, freeTextIDs: Set<UUID>, strokeIDs: Set<UUID> = [], connectorIDs: Set<UUID> = [],
            diagramIDs: Set<UUID> = []
        ) {
            self.itemIDs = itemIDs
            self.freeTextIDs = freeTextIDs
            self.strokeIDs = strokeIDs
            self.connectorIDs = connectorIDs
            self.diagramIDs = diagramIDs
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
            var strokes: [UUID: Placed<InkStroke>] = [:]
            if !strokeIDs.isEmpty {
                for (index, stroke) in board.ink.enumerated() where strokeIDs.contains(stroke.id) {
                    strokes[stroke.id] = Placed(value: stroke, index: index)
                }
            }
            var connectors: [UUID: Placed<BoardConnector>] = [:]
            if !connectorIDs.isEmpty {
                for (index, connector) in board.connectors.enumerated() where connectorIDs.contains(connector.id) {
                    connectors[connector.id] = Placed(value: connector, index: index)
                }
            }
            var diagrams: [UUID: Placed<BoardDiagram>] = [:]
            for (index, diagram) in board.diagrams.enumerated() where diagramIDs.contains(diagram.id) {
                diagrams[diagram.id] = Placed(value: diagram, index: index)
            }
            self.diagrams = diagrams
            self.items = items
            self.freeTexts = freeTexts
            self.strokes = strokes
            self.connectors = connectors
        }

        /// Cartões, textos, traços e ligações que ainda não existem: o "antes" de uma criação (um traço desenhado ou uma ligação
        /// nova, por exemplo).
        public static func absent(
            itemIDs: Set<UUID> = [], freeTextIDs: Set<UUID> = [], strokeIDs: Set<UUID> = [], connectorIDs: Set<UUID> = [],
            diagramIDs: Set<UUID> = []
        ) -> Snapshot {
            Snapshot(
                board: Board(), itemIDs: itemIDs, freeTextIDs: freeTextIDs, strokeIDs: strokeIDs, connectorIDs: connectorIDs,
                diagramIDs: diagramIDs)
        }

        /// O cartão como estava neste instante; `nil` se não existia.
        public func item(id: UUID) -> BoardItem? { items[id]?.value }

        /// O texto livre como estava neste instante; `nil` se não existia.
        public func freeText(id: UUID) -> BoardFreeText? { freeTexts[id]?.value }

        /// O traço como estava neste instante; `nil` se não existia.
        public func stroke(id: UUID) -> InkStroke? { strokes[id]?.value }

        /// A ligação como estava neste instante; `nil` se não existia.
        public func connector(id: UUID) -> BoardConnector? { connectors[id]?.value }
    }

    public let before: Snapshot
    public let after: Snapshot

    init(before: Snapshot, after: Snapshot) {
        self.before = before
        self.after = after
    }

    /// A alteração criou ou apagou algum cartão, texto, traço ou ligação, em vez de só mudar campos.
    public var changesPresence: Bool {
        Set(before.items.keys) != Set(after.items.keys) || Set(before.freeTexts.keys) != Set(after.freeTexts.keys)
            || Set(before.strokes.keys) != Set(after.strokes.keys) || Set(before.connectors.keys) != Set(after.connectors.keys)
            || Set(before.diagrams.keys) != Set(after.diagrams.keys)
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
    /// O estado atual destes cartões, textos livres, traços e ligações, para comparar depois de uma alteração (`edit(since:)`).
    /// Com `includingContents`, uma pasta leva junto tudo que há nela, em qualquer nível: é o que apagar uma pasta remove.
    /// Para limpar a tinta, cite todos os traços (`board.ink`): desfazer devolve cada um ao seu lugar.
    ///
    /// As ligações que tocam os cartões citados (com o conteúdo das pastas, quando `includingContents`) entram sozinhas, além das
    /// de `connectorIDs`: apagar um cartão leva as ligações dele (`Board.remove(id:)`), e desfazer devolve as duas coisas.
    public func snapshot(
        itemIDs: Set<UUID> = [], freeTextIDs: Set<UUID> = [], strokeIDs: Set<UUID> = [], connectorIDs: Set<UUID> = [],
        diagramIDs: Set<UUID> = [], includingContents: Bool = false
    ) -> BoardEdit.Snapshot {
        var ids = itemIDs
        if includingContents {
            for id in itemIDs where item(id: id)?.kind == .folder {
                ids.formUnion(board.descendants(of: id).map(\.id))
            }
        }
        return BoardEdit.Snapshot(
            board: board, itemIDs: ids, freeTextIDs: freeTextIDs, strokeIDs: strokeIDs,
            connectorIDs: connectorIDs.union(board.connectorIDs(touching: ids)), diagramIDs: diagramIDs)
    }

    /// O que mudou nos cartões, textos, traços e ligações de `before` desde aquele instante.
    /// - Returns: `nil` se nada mudou neles.
    public func edit(since before: BoardEdit.Snapshot) -> BoardEdit? {
        let after = BoardEdit.Snapshot(
            board: board, itemIDs: before.itemIDs, freeTextIDs: before.freeTextIDs, strokeIDs: before.strokeIDs,
            connectorIDs: before.connectorIDs, diagramIDs: before.diagramIDs)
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
    /// - Traços: o desenhado sai e o apagado volta ao lugar que tinha na lista (quem fica por cima). Um traço não muda depois de
    ///   desenhado, então não há campo para voltar.
    /// - Ligações, depois dos cartões (as pontas precisam ter voltado): a criada sai; a apagada volta ao lugar que tinha na lista,
    ///   se as duas pontas estão no mural e o par continua livre; a alterada volta a ponta de seta, a cor e o sentido que
    ///   continuam como a alteração deixou. Uma ligação que saiu junto com um cartão tirado aqui entra no inverso, para refazer.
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
        Self.revertStrokes(edit, in: &candidate)
        // Depois dos cartões: uma ligação só volta com as duas pontas no mural.
        Self.revertConnectors(edit, in: &candidate)
        Self.revertDiagrams(edit, in: &candidate)
        candidate.formatVersion = candidate.requiredFormatVersion
        guard candidate != original else { return nil }

        let itemIDs = edit.before.itemIDs.union(removed.map(\.id))
        let freeTextIDs = edit.before.freeTextIDs
        let strokeIDs = edit.before.strokeIDs
        // Como em `snapshot`: as ligações dos cartões citados entram, inclusive as que saíram junto com um cartão tirado aqui.
        let connectorIDs = edit.before.connectorIDs.union(original.connectorIDs(touching: itemIDs))
        let inverse = BoardEdit(
            before: BoardEdit.Snapshot(
                board: original, itemIDs: itemIDs, freeTextIDs: freeTextIDs, strokeIDs: strokeIDs, connectorIDs: connectorIDs,
                diagramIDs: edit.before.diagramIDs),
            after: BoardEdit.Snapshot(
                board: candidate, itemIDs: itemIDs, freeTextIDs: freeTextIDs, strokeIDs: strokeIDs, connectorIDs: connectorIDs,
                diagramIDs: edit.before.diagramIDs))
        board = candidate
        let saved = persist()
        var names = Set<String>()
        for item in removed { names.formUnion(item.assetFileNames) }
        releaseFiles(named: Array(names), saved: saved)
        return inverse
    }

    private static func revertDiagrams(_ edit: BoardEdit, in board: inout Board) {
        for id in edit.before.diagramIDs {
            let target = edit.before.diagrams[id]
            let made = edit.after.diagrams[id]
            let index = board.diagrams.firstIndex { $0.id == id }
            switch (target, made, index) {
            case (nil, .some(let made), .some(let index)) where board.diagrams[index] == made.value:
                board.diagrams.remove(at: index)
            case (.some(let target), nil, nil):
                board.diagrams.insert(target.value, at: min(target.index, board.diagrams.count))
            case (.some(let target), .some(let made), .some(let index)):
                var current = board.diagrams[index]
                restore(\.position, of: &current, made: made.value, target: target.value)
                restore(\.diagram, of: &current, made: made.value, target: target.value)
                board.diagrams[index] = current
            default:
                break
            }
        }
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
        restore(\.tags, of: &item, made: made, target: target)
        restore(\.highlights, of: &item, made: made, target: target)
        restore(\.title, of: &item, made: made, target: target)
        restore(\.titleSetByUser, of: &item, made: made, target: target)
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

    /// Traços: tira os desenhados e devolve os apagados, cada um no lugar que tinha na lista (ou no fim, se a lista encurtou).
    /// Um traço que já voltou, ou que já saiu por outro caminho, fica como está. A volta não olha o limite de traços do mural:
    /// desfazer devolve o que a pessoa tinha.
    private static func revertStrokes(_ edit: BoardEdit, in board: inout Board) {
        guard !edit.before.strokeIDs.isEmpty else { return }
        var present = Set<UUID>()
        for stroke in board.ink where edit.before.strokeIDs.contains(stroke.id) { present.insert(stroke.id) }
        var removing = Set<UUID>()
        var placing: [(stroke: InkStroke, index: Int)] = []
        for id in edit.before.strokeIDs {
            switch (edit.before.strokes[id], edit.after.strokes[id], present.contains(id)) {
            case (nil, .some, true):
                removing.insert(id)
            case (.some(let target), nil, false):
                placing.append((target.value, target.index))
            default:
                continue
            }
        }
        board.ink.removeAll { removing.contains($0.id) }
        // Em ordem crescente de lugar: cada um entra na posição de antes, contando os que já voltaram na frente dele.
        for entry in placing.sorted(by: { $0.index < $1.index }) {
            board.ink.insert(entry.stroke, at: min(entry.index, board.ink.count))
        }
    }

    /// Ligações: tira as criadas, devolve as apagadas e volta ponta de seta, cor e sentido. Roda depois de `revertItems`, porque
    /// uma ligação apagada junto com um cartão só pode voltar depois dele.
    ///
    /// A apagada volta ao lugar que tinha na lista (ou ao fim, se a lista encurtou) só se continua dentro das regras
    /// (`Board.isValidConnector`): as duas pontas no mural e o sentido livre. Uma ponta apagada depois, ou outra ligação feita no mesmo
    /// par, deixa a ligação de fora. Como na tinta, a volta não olha o teto de ligações: desfazer devolve o que a pessoa tinha.
    private static func revertConnectors(_ edit: BoardEdit, in board: inout Board) {
        guard !edit.before.connectorIDs.isEmpty else { return }
        var indexByID: [UUID: Int] = [:]
        for (index, connector) in board.connectors.enumerated() where edit.before.connectorIDs.contains(connector.id) {
            indexByID[connector.id] = index
        }
        var removing = Set<UUID>()
        var placing: [(connector: BoardConnector, index: Int)] = []
        for id in edit.before.connectorIDs {
            switch (edit.before.connectors[id], edit.after.connectors[id], indexByID[id]) {
            case (nil, .some, .some):
                removing.insert(id)
            case (.some(let target), nil, nil):
                placing.append((target.value, target.index))
            case (.some(let target), .some(let made), .some(let index)):
                var connector = board.connectors[index]
                restore(\.head, of: &connector, made: made.value, target: target.value)
                restore(\.color, of: &connector, made: made.value, target: target.value)
                restore(\.from, of: &connector, made: made.value, target: target.value)
                restore(\.to, of: &connector, made: made.value, target: target.value)
                // Tudo ou nada: se as pontas de antes não valem mais (o sentido original foi ocupado por outra ligação, ou um
                // cartão sumiu), a ligação fica como está, sem ponta de seta nem cor restauradas.
                if connector != board.connectors[index], board.isValidConnector(connector) { board.connectors[index] = connector }
            default:
                continue
            }
        }
        board.connectors.removeAll { removing.contains($0.id) }
        // Em ordem crescente de lugar, como os traços; cada uma confere as regras contra as que já voltaram na frente dela.
        for entry in placing.sorted(by: { $0.index < $1.index }) where board.isValidConnector(entry.connector) {
            board.connectors.insert(entry.connector, at: min(entry.index, board.connectors.count))
        }
    }
}
