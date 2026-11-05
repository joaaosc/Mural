import Foundation
import Testing

@testable import MuralKit

/// Um id fixo e legível: 1 vira `00000000-0000-0000-0000-000000000001`.
private func id(_ number: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
}

/// Datas fixas, para dois arquivos do mesmo mural terem os mesmos bytes.
private func date(_ seconds: Int) -> Date {
    Date(timeIntervalSinceReferenceDate: Double(seconds))
}

private func sticky(_ number: Int, in parent: Int? = nil) -> BoardItem {
    BoardItem(
        id: id(number), kind: .sticky, title: "Post-it \(number)", createdAt: date(number), parentID: parent.map(id),
        position: BoardPoint(x: Double(number) * 300, y: 0))
}

private func folder(_ number: Int) -> BoardItem {
    BoardItem(id: id(number), kind: .folder, title: "Pasta \(number)", createdAt: date(number), position: BoardPoint(x: 0, y: 600))
}

private func connector(_ number: Int, from: Int, to: Int, createdAt: Int = 100) -> BoardConnector {
    BoardConnector(id: id(number), from: id(from), to: id(to), createdAt: date(createdAt))
}

private func encoded<Value: Encodable>(_ value: Value) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try encoder.encode(value)
}

private func object<Value: Encodable>(_ value: Value) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: encoded(value)) as? [String: Any])
}

private func decodeConnector(_ object: [String: Any]) throws -> BoardConnector {
    try JSONDecoder().decode(BoardConnector.self, from: JSONSerialization.data(withJSONObject: object))
}

/// 101 cartões e `count` ligações, cada uma num par diferente (101 cartões dão 5 050 pares), na ordem dos pares.
private func crowded(count: Int) -> (items: [BoardItem], connectors: [BoardConnector]) {
    let items = (1...101).map { sticky($0) }
    var connectors: [BoardConnector] = []
    for first in 1...101 {
        for second in (first + 1)..<102 where connectors.count < count {
            connectors.append(connector(10_000 + connectors.count, from: first, to: second))
        }
    }
    return (items, connectors)
}

@MainActor
private func makeModel(_ board: Board, persistence: BoardModel.Persistence = .deferred) -> (BoardModel, URL) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "MuralConnector-\(UUID().uuidString)", isDirectory: true)
    return (BoardModel(board: board, store: BoardStore(directory: directory), persistence: persistence), directory)
}

@Suite("Ligações entre cartões")
struct BoardConnectorTests {
    // MARK: Formato

    @Test("Mural sem ligações grava os mesmos bytes de antes, sem a chave; sem a última ligação, os bytes voltam")
    func boardWithoutConnectorsKeepsItsBytes() throws {
        let plain = Board(items: [sticky(1), sticky(2)])
        let plainData = try encoded(plain)
        #expect(try Set(object(plain).keys) == ["formatVersion", "items"])
        #expect(try JSONDecoder().decode(Board.self, from: plainData).connectors.isEmpty)

        var linked = plain
        // O resultado vai numa constante: o `#expect` não aceita chamar um método `mutating` dentro dele.
        let added = linked.addConnector(connector(10, from: 1, to: 2))
        #expect(added)
        #expect(try object(linked)["connectors"] != nil)

        #expect(linked.removeConnectors(ids: [id(10)]) == 1)
        #expect(try encoded(linked) == plainData, "sem a última ligação, o arquivo é o de antes")
    }

    @Test("Com ligação o mural exige a versão das ligações, também no iCloud; sem a última, volta à de antes")
    func connectorsRequireTheirVersion() {
        // A constante, e não o número, para a renumeração ao juntar com outro trabalho mudar um lugar só.
        #expect(Board.integrationsFormatVersion == Board.currentFormatVersion)
        #expect(Board.connectorsFormatVersion < Board.integrationsFormatVersion)
        #expect(Board.connectorsFormatVersion > Board.tagsFormatVersion)

        var board = Board(items: [sticky(1), sticky(2)])
        #expect(board.formatVersion == 1)
        let added = board.addConnector(connector(10, from: 1, to: 2))
        #expect(added)
        #expect(board.formatVersion == Board.connectorsFormatVersion)
        #expect(board.requiredFormatVersion == Board.connectorsFormatVersion)
        #expect(board.syncFormatVersion == Board.connectorsFormatVersion, "as ligações vão ao iCloud, então o registro do mural conta")
        #expect(Board(items: board.items, connectors: board.connectors).formatVersion == Board.connectorsFormatVersion)

        #expect(board.removeConnectors(ids: [id(10)]) == 1)
        #expect(board.formatVersion == 1, "sem ligação, o mural volta a abrir nas builds anteriores")
        #expect(board.syncFormatVersion == 1, "e o registro do mural no iCloud volta à versão de antes")

        // A tinta continua fora da versão do iCloud, com ou sem ligação.
        var inked = Board(
            items: [sticky(1), sticky(2)], ink: [InkStroke(points: [BoardPoint(x: 1, y: 1)], width: 2, color: .black, tool: .pen)])
        #expect(inked.requiredFormatVersion == 15 && inked.syncFormatVersion == 1)
        let linkedInk = inked.addConnector(connector(11, from: 1, to: 2))
        #expect(linkedInk)
        #expect(inked.syncFormatVersion == Board.connectorsFormatVersion)
    }

    @Test("A ligação vai e volta igual pelo arquivo; sem cor, a chave da cor fica de fora")
    func connectorRoundTrips() throws {
        let plain = connector(10, from: 1, to: 2)
        let plainObject = try object(plain)
        #expect(Set(plainObject.keys) == ["id", "from", "to", "head", "createdAt"])
        #expect(plainObject["head"] as? String == "end", "a seta na chegada é o padrão")
        #expect(try decodeConnector(plainObject) == plain)

        let colored = BoardConnector(
            id: id(11), from: id(2), to: id(1), head: .both, color: InkColor(red: 200, green: 30, blue: 30), createdAt: date(7))
        #expect(try object(colored)["color"] as? String == "#C81E1EFF")
        #expect(try decodeConnector(object(colored)) == colored)

        let board = Board(items: [sticky(1), sticky(2)], connectors: [colored])
        #expect(try JSONDecoder().decode(Board.self, from: encoded(board)) == board)
    }

    @Test("Leitura estrita: ponta de seta desconhecida ou campo obrigatório ausente não abre a ligação nem o mural")
    func strictDecoding() throws {
        let valid = try object(connector(10, from: 1, to: 2))
        var unknownHead = valid
        unknownHead["head"] = "arrow"
        #expect(throws: DecodingError.self) { try decodeConnector(unknownHead) }
        for key in ["id", "from", "to", "head", "createdAt"] {
            var missing = valid
            missing.removeValue(forKey: key)
            #expect(throws: DecodingError.self, "sem \(key)") { try decodeConnector(missing) }
        }

        var board = try object(Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)]))
        board["connectors"] = [unknownHead]
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Board.self, from: JSONSerialization.data(withJSONObject: board))
        }
    }

    // MARK: Regras

    @Test("Recusa laço, ponta que não é cartão, par repetido no mesmo sentido e id repetido; outro par entra")
    func rulesRefuseInvalidConnectors() {
        var board = Board(items: [sticky(1), sticky(2), sticky(3)])
        let first = board.addConnector(connector(10, from: 1, to: 2))
        #expect(first)
        let linked = board

        #expect(board.connectorRefusal(for: connector(11, from: 1, to: 1)) == .sameItem)
        #expect(board.connectorRefusal(for: connector(12, from: 1, to: 99)) == .missingItem)
        #expect(board.connectorRefusal(for: connector(13, from: 1, to: 2)) == .pairTaken)
        #expect(board.connectorRefusal(for: connector(14, from: 2, to: 1)) == nil, "B→A pode existir junto com A→B")
        let refused: [(name: String, connector: BoardConnector)] = [
            ("laço", connector(11, from: 1, to: 1)),
            ("ponta que não é cartão do mural", connector(12, from: 1, to: 99)),
            ("mesmo par, mesmo sentido", connector(13, from: 1, to: 2)),
            ("id que já está no mural", connector(10, from: 2, to: 3)),
        ]
        for attempt in refused {
            let added = board.addConnector(attempt.connector)
            #expect(!added, "\(attempt.name) entrou")
        }
        #expect(board == linked, "nenhuma recusa mexe no mural")

        let back = board.addConnector(connector(14, from: 2, to: 1))
        #expect(back, "o sentido contrário entra")
        let other = board.addConnector(connector(15, from: 3, to: 2))
        #expect(other)
        #expect(board.connectors.map(\.id) == [id(10), id(14), id(15)], "a nova fica por cima, no fim da lista")
    }

    @Test("O mural guarda no máximo maximumConnectors ligações; apagar uma abre lugar")
    func connectorCap() {
        let full = crowded(count: Board.maximumConnectors)
        var board = Board(items: full.items, connectors: full.connectors)
        let free = connector(9_000, from: 100, to: 101)
        #expect(board.isValidConnector(free), "o par ainda está livre: só o teto recusa")
        let overCap = board.addConnector(free)
        #expect(!overCap)
        #expect(board.connectors.count == Board.maximumConnectors)

        #expect(board.removeConnectors(ids: [full.connectors[0].id]) == 1)
        let afterRemoval = board.addConnector(free)
        #expect(afterRemoval)
    }

    @Test("Trocar ponta, cor e sentido vale no mesmo lugar da lista; par ocupado, laço e id desconhecido não")
    func updateFollowsRules() {
        var board = Board(
            items: [sticky(1), sticky(2), sticky(3)], connectors: [connector(10, from: 1, to: 2), connector(11, from: 2, to: 3)])
        var changed = board.connectors[0]
        changed.head = .both
        changed.color = InkColor(red: 0, green: 0, blue: 255)
        let changedOnce = board.updateConnector(changed)
        let changedTwice = board.updateConnector(changed)
        #expect(changedOnce && !changedTwice, "na segunda vez já estava assim")
        let reversed = board.updateConnector(changed.reversed())
        #expect(reversed)
        #expect(board.connectors[0].from == id(2) && board.connectors[0].to == id(1))
        #expect(board.connectors.map(\.id) == [id(10), id(11)])

        let settled = board
        var taken = board.connectors[0]
        taken.to = id(3)
        var loop = board.connectors[0]
        loop.to = loop.from
        let refused: [(name: String, connector: BoardConnector)] = [
            ("par da outra ligação (2→3)", taken), ("laço", loop),
            ("id desconhecido", BoardConnector(id: id(99), from: id(1), to: id(3))),
        ]
        for attempt in refused {
            let updated = board.updateConnector(attempt.connector)
            #expect(!updated, "\(attempt.name) entrou")
        }
        #expect(board == settled, "nenhuma recusa mexe no mural")

        var withOpposite = Board(
            items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2), connector(11, from: 2, to: 1)])
        let flipped = withOpposite.updateConnector(withOpposite.connectors[0].reversed())
        #expect(!flipped, "inverter para um sentido que já existe repetiria o par")

        var moved = board.connectors[0]
        moved.from = id(1)
        moved.to = id(3)
        let reattached = board.updateConnector(moved)
        #expect(reattached, "trocar o cartão de uma ponta vale num par livre")
    }

    // MARK: Cascata

    @Test("Apagar um cartão leva as ligações dele; apagar uma pasta leva as do conteúdo; as outras ficam")
    func removingItemsRemovesTheirConnectors() {
        let board = Board(
            items: [folder(1), sticky(2, in: 1), sticky(3), sticky(4), sticky(5)],
            connectors: [
                connector(10, from: 2, to: 3), connector(11, from: 3, to: 4), connector(12, from: 4, to: 5),
                connector(13, from: 1, to: 5),
            ])
        #expect(board.connectorIDs(touching: [id(3)]) == [id(10), id(11)])
        #expect(board.connectorIDs(touching: []).isEmpty)

        var single = board
        #expect(single.remove(id: id(4)).map(\.id) == [id(4)])
        #expect(single.connectors.map(\.id) == [id(10), id(13)])

        var withContents = board
        #expect(Set(withContents.remove(id: id(1)).map(\.id)) == [id(1), id(2)])
        #expect(withContents.connectors.map(\.id) == [id(11), id(12)], "a do cartão de dentro da pasta sai junto")

        var lonely = Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)])
        lonely.remove(id: id(2))
        #expect(lonely.connectors.isEmpty)
        #expect(lonely.formatVersion == 1, "sem a última ligação, a versão volta")
    }

    // MARK: Conserto

    @Test("O conserto poda ponta sumida, laço, id repetido e par repetido no mesmo sentido; fica a mais antiga em qualquer ordem")
    func repairPrunesInvalidConnectors() {
        let items = [sticky(1), sticky(2), sticky(3)]
        let older = connector(10, from: 1, to: 2, createdAt: 1)
        let newer = connector(11, from: 1, to: 2, createdAt: 5)
        let opposite = connector(15, from: 2, to: 1, createdAt: 7)
        let orphan = connector(12, from: 1, to: 99)
        let loop = connector(13, from: 3, to: 3)
        let kept = connector(14, from: 2, to: 3)
        let repeatedID = connector(14, from: 1, to: 3)
        for list in [[newer, orphan, older, loop, kept, repeatedID, opposite], [opposite, kept, older, repeatedID, loop, newer, orphan]] {
            var board = Board(items: items)
            board.connectors = list
            #expect(board.repairStructure().isEmpty, "nenhum cartão precisou ir ao mural")
            #expect(board.connectors == list.filter { $0 == older || $0 == kept || $0 == opposite }, "ficam na ordem em que estavam")
            #expect(board.formatVersion == Board.connectorsFormatVersion)
        }

        var clean = Board(items: items, connectors: [older, kept, opposite])
        let untouched = clean
        clean.repairStructure()
        #expect(clean == untouched, "nada a consertar, nada muda")
    }

    @Test("As ligações dos dois sentidos ficam, mesmo com a de volta mais antiga, nas duas ordens da lista")
    func oppositeDirectionsBothSurviveInAnyOrder() {
        let items = Set([id(1), id(2)])
        let forward = connector(10, from: 1, to: 2, createdAt: 5)
        let back = connector(11, from: 2, to: 1, createdAt: 1)
        #expect(Board.validConnectors([forward, back], itemIDs: items) == [forward, back])
        #expect(Board.validConnectors([back, forward], itemIDs: items) == [back, forward])
    }

    // MARK: Importação

    @Test("A importação aplica as regras e o teto, e dá um id novo à ligação de id repetido")
    func importNormalizesConnectors() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralConnectorImport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let items = [sticky(1), sticky(2), sticky(3)]
        var board = Board(items: items)
        board.connectors = [
            connector(10, from: 1, to: 2), connector(10, from: 2, to: 3), connector(11, from: 1, to: 2),
            connector(12, from: 1, to: 99), connector(13, from: 3, to: 3),
        ]
        board.formatVersion = Board.connectorsFormatVersion
        let normalized = try BoardImportNormalizer.normalize(board, itemsURL: root)
        #expect(normalized.connectors.count == 2)
        #expect(normalized.connectors.first == board.connectors[0])
        let renamed = try #require(normalized.connectors.last)
        #expect(renamed.id != id(10), "o id repetido ganhou um novo")
        #expect(renamed.from == id(2) && renamed.to == id(3))
        #expect(normalized.formatVersion == Board.connectorsFormatVersion)

        var broken = Board(items: items)
        broken.connectors = [connector(12, from: 1, to: 99)]
        broken.formatVersion = Board.connectorsFormatVersion
        let cleaned = try BoardImportNormalizer.normalize(broken, itemsURL: root)
        #expect(cleaned.connectors.isEmpty)
        #expect(cleaned.formatVersion == 1, "sem ligação que fique, a versão volta à do resto")

        let crowd = crowded(count: Board.maximumConnectors + 10)
        let capped = BoardImportNormalizer.normalizedConnectors(crowd.connectors, items: crowd.items)
        #expect(capped == Array(crowd.connectors.prefix(Board.maximumConnectors)), "ficam as primeiras, até o teto")
    }

    // MARK: Junção do iCloud

    // As regras da junção das ligações que chegam (nova, mudada, apagada, par repetido, cópia de conflito) estão em
    // `BoardMergeTests`. Aqui fica o caso de nenhuma ligação chegar.
    @Test("Sem ligação chegando do iCloud, a junção mantém as daqui e poda as que perderam uma ponta")
    func mergeWithoutRemoteConnectorsKeepsLocalOnesAndPrunesOrphans() {
        let items = [sticky(1), sticky(2), sticky(3)]
        let base = Board(items: items)
        let local = Board(items: items, connectors: [connector(10, from: 1, to: 2), connector(11, from: 2, to: 3)])
        var changed = sticky(1)
        changed.title = "Mudou lá"

        let result = BoardMerge.apply(RemoteBoardChanges(savedItems: [changed], deletedItemIDs: [id(3)]), to: local, base: base)
        #expect(result.board.connectors == [local.connectors[0]], "a ligação ao cartão apagado lá sai; a outra fica")
        #expect(result.board.item(id: id(1))?.title == "Mudou lá")
        #expect(result.board.formatVersion == Board.connectorsFormatVersion)

        let lonely = BoardMerge.apply(RemoteBoardChanges(deletedItemIDs: [id(2)]), to: local, base: base)
        #expect(lonely.board.connectors.isEmpty)
        #expect(lonely.board.formatVersion == 1)

        // Sem nada chegando, e com o que chegou sem ligações, o mural daqui volta idêntico.
        #expect(BoardMerge.apply(RemoteBoardChanges(), to: local, base: base).board == local)
    }

    // MARK: Desfazer

    @Test("Ligar dois cartões e desfazer tira a ligação; refazer a devolve")
    @MainActor
    func undoCreation() throws {
        let (model, _) = makeModel(Board(items: [sticky(1), sticky(2)]))
        let created = try #require(model.addConnector(from: id(1), to: id(2)))
        #expect(created.head == .end && created.color == nil)
        let edit = try #require(model.edit(since: .absent(connectorIDs: [created.id])))
        #expect(edit.changesPresence)

        let redo = try #require(model.revert(edit))
        #expect(model.board.connectors.isEmpty)
        #expect(model.board.formatVersion == 1)
        #expect(model.revert(redo) != nil)
        #expect(model.board.connectors == [created])
    }

    @Test("Apagar um cartão com ligações e desfazer devolve o cartão e as ligações, no mesmo lugar da lista")
    @MainActor
    func undoDeletionRestoresCardAndConnectors() throws {
        let (model, _) = makeModel(
            Board(
                items: [sticky(1), sticky(2), sticky(3)],
                connectors: [connector(10, from: 1, to: 2), connector(11, from: 3, to: 1), connector(12, from: 2, to: 3)]))
        let original = model.board
        let before = model.snapshot(itemIDs: [id(2)], includingContents: true)
        #expect(before.connectorIDs == [id(10), id(12)], "as ligações do cartão entram sozinhas")
        model.delete(id(2))
        #expect(model.board.connectors.map(\.id) == [id(11)])

        let edit = try #require(model.edit(since: before))
        #expect(edit.changesPresence)
        let redo = try #require(model.revert(edit))
        #expect(model.board == original)
        #expect(model.revert(redo) != nil)
        #expect(model.board.item(id: id(2)) == nil)
        #expect(model.board.connectors.map(\.id) == [id(11)])
    }

    @Test("Apagar uma pasta com conteúdo ligado e desfazer devolve a pasta, o conteúdo e as ligações")
    @MainActor
    func undoFolderDeletionRestoresContentsConnectors() throws {
        let (model, _) = makeModel(
            Board(
                items: [folder(1), sticky(2, in: 1), sticky(3)],
                connectors: [connector(10, from: 2, to: 3), connector(11, from: 3, to: 1)]))
        let original = model.board
        let before = model.snapshot(itemIDs: [id(1)], includingContents: true)
        #expect(before.connectorIDs == [id(10), id(11)])
        model.delete(id(1))
        #expect(model.board.connectors.isEmpty)

        let edit = try #require(model.edit(since: before))
        #expect(model.revert(edit) != nil)
        #expect(model.board == original)
    }

    @Test("Mudar ponta, cor ou sentido e desfazer volta o campo; refazer o leva de novo")
    @MainActor
    func undoFieldChanges() throws {
        let red = InkColor(red: 255, green: 0, blue: 0)
        let changes: [(name: String, apply: @MainActor (BoardModel) -> Bool)] = [
            ("ponta", { $0.setConnectorHead(.both, id: id(10)) }),
            ("cor", { $0.setConnectorColor(red, id: id(10)) }),
            ("sentido", { $0.reverseConnector(id: id(10)) }),
        ]
        for change in changes {
            let (model, _) = makeModel(Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)]))
            let original = model.board
            let before = model.snapshot(connectorIDs: [id(10)])
            #expect(change.apply(model), "\(change.name) não mudou a ligação")
            let changed = model.board
            let edit = try #require(model.edit(since: before), "\(change.name)")
            #expect(!edit.changesPresence)

            let redo = try #require(model.revert(edit), "\(change.name)")
            #expect(model.board == original, "\(change.name) não voltou")
            #expect(model.revert(redo) != nil)
            #expect(model.board == changed, "\(change.name) não foi refeito")
        }
    }

    @Test("Desfazer volta só o campo que a alteração mudou: uma mudança feita depois em outro campo fica")
    @MainActor
    func undoKeepsLaterChangesToOtherFields() throws {
        let (model, _) = makeModel(Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)]))
        let before = model.snapshot(connectorIDs: [id(10)])
        #expect(model.setConnectorHead(BoardConnector.Head.none, id: id(10)))
        let edit = try #require(model.edit(since: before))
        #expect(model.reverseConnector(id: id(10)))

        #expect(model.revert(edit) != nil)
        let current = try #require(model.board.connector(id: id(10)))
        #expect(current.head == .end, "a ponta voltou")
        #expect(current.from == id(2) && current.to == id(1), "o sentido invertido depois ficou")
    }

    @Test("Desfazer não devolve a ligação se uma ponta sumiu ou se o par foi ligado de novo depois")
    @MainActor
    func undoRespectsRules() throws {
        let (model, _) = makeModel(
            Board(items: [sticky(1), sticky(2), sticky(3)], connectors: [connector(10, from: 1, to: 2), connector(11, from: 2, to: 3)]))
        let removeFirst = model.snapshot(connectorIDs: [id(10)])
        #expect(model.removeConnectors(ids: [id(10)]))
        let firstRemoval = try #require(model.edit(since: removeFirst))
        let relinked = try #require(model.addConnector(from: id(1), to: id(2)))
        #expect(model.revert(firstRemoval) == nil, "o sentido 1→2 está ocupado pela ligação nova")
        #expect(model.board.connectors.map(\.id) == [id(11), relinked.id])

        let removeSecond = model.snapshot(connectorIDs: [id(11)])
        #expect(model.removeConnectors(ids: [id(11)]))
        let secondRemoval = try #require(model.edit(since: removeSecond))
        model.delete(id(3))
        #expect(model.revert(secondRemoval) == nil, "o cartão 3 não está mais no mural")
    }

    @Test("Desfazer um Inverter cujo sentido original foi ocupado depois não restaura nada daquela ligação (tudo ou nada)")
    @MainActor
    func undoReverseIsAllOrNothing() throws {
        let red = InkColor(red: 255, green: 0, blue: 0)
        let (model, _) = makeModel(Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)]))
        let before = model.snapshot(connectorIDs: [id(10)])
        #expect(model.reverseConnector(id: id(10)))
        #expect(model.setConnectorHead(.both, id: id(10)))
        #expect(model.setConnectorColor(red, id: id(10)))
        let edit = try #require(model.edit(since: before))
        let occupying = try #require(model.addConnector(from: id(1), to: id(2)), "o sentido 1→2 ficou livre")
        let current = model.board

        _ = model.revert(edit)
        #expect(model.board == current, "sentido, ponta e cor ficam como estavam")
        #expect(model.board.connector(id: id(10))?.from == id(2))
        #expect(model.board.connector(id: occupying.id) != nil)
    }

    // MARK: Modelo

    @Test("O modelo recusa com aviso: laço, cartão que não existe, par já ligado no mesmo sentido e mural só para ver")
    @MainActor
    func modelRefusesWithMessage() throws {
        let (model, _) = makeModel(Board(items: [sticky(1), sticky(2)], connectors: [connector(10, from: 1, to: 2)]))
        let original = model.board
        for (from, to) in [(1, 1), (1, 99), (1, 2)] {
            model.lastError = nil
            #expect(model.addConnector(from: id(from), to: id(to)) == nil)
            #expect(model.lastError != nil, "\(from)→\(to) sem aviso")
        }
        #expect(!model.removeConnectors(ids: [id(99)]))
        #expect(!model.setConnectorHead(.end, id: id(10)), "já tinha essa ponta")
        #expect(model.board == original)

        let opposite = try #require(model.addConnector(from: id(2), to: id(1)), "B→A entra junto com A→B")
        model.lastError = nil
        #expect(!model.reverseConnector(id: id(10)), "inverter repetiria B→A")
        #expect(model.lastError == "Já existe uma ligação neste sentido entre estes cartões.")
        #expect(model.removeConnectors(ids: [opposite.id]))
        #expect(model.board == original)

        model.isReadOnly = true
        model.lastError = nil
        #expect(model.addConnector(from: id(2), to: id(1)) == nil)
        #expect(model.lastError == BoardModel.readOnlyMessage)
        #expect(!model.removeConnectors(ids: [id(10)]))
        #expect(!model.setConnectorColor(InkColor.black, id: id(10)))
        #expect(!model.reverseConnector(id: id(10)))
        #expect(model.board == original)
    }

    @Test("Com gravação imediata, ligar, mudar e apagar chegam ao disco")
    @MainActor
    func immediatePersistenceSavesConnectors() throws {
        let (model, directory) = makeModel(Board(items: [sticky(1), sticky(2)]), persistence: .immediate)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)

        let created = try #require(model.addConnector(from: id(1), to: id(2)))
        #expect(try store.load()?.connectors.map(\.id) == [created.id])
        #expect(model.reverseConnector(id: created.id))
        #expect(try store.load()?.connectors.first?.from == id(2))
        #expect(model.removeConnectors(ids: [created.id]))
        #expect(try store.load()?.connectors.isEmpty == true)
    }
}
