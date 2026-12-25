#if DEBUG
import CloudKit
import Foundation
import MuralKit
import Testing

@testable import MuralSync

/// A ponte com o CloudKit sem rede e sem container: só `CKRecord` e `CKError` montados à mão. O motor de verdade (`CKSyncEngine`) não
/// tem teste automático; o que decide está nos testes do coordenador, e aqui fica a tradução de tipos.
@Suite("Ponte com o CloudKit: conversão de registros e erros")
struct CloudKitConversionTests {
    private static let zoneName = SyncFixtures.zone.name

    // MARK: Auxiliares

    private func ckRecord(
        _ type: CloudSchema.RecordType = .card, name: String = UUID().uuidString, owner: String = CKCurrentUserDefaultName
    ) -> CKRecord {
        let zone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: owner)
        return CKRecord(recordType: type.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zone))
    }

    private func set(_ record: CKRecord, _ key: String, _ value: any CKRecordValue) {
        record.setObject(value, forKey: key)
    }

    private func roundTrip(_ record: CloudRecord) throws -> CloudRecord {
        try CloudRecord(try record.makeCKRecord())
    }

    // MARK: Zona e identificador

    @Test("O dono padrão da zona é o `CKCurrentUserDefaultName` do CloudKit")
    func defaultOwnerNameMatchesCloudKit() {
        #expect(CloudZoneID.defaultOwnerName == CKCurrentUserDefaultName)
        #expect(CloudZoneID(name: Self.zoneName).ckZoneID.ownerName == CKCurrentUserDefaultName)
    }

    @Test(
        "A zona vai e volta sem trocar o dono, do lado do dono e do lado do convidado",
        arguments: [CKCurrentUserDefaultName, "_a1b2c3d4e5f6"])
    func zoneRoundTripKeepsOwner(owner: String) {
        let zone = CloudZoneID(name: Self.zoneName, ownerName: owner)
        #expect(zone.ckZoneID.zoneName == Self.zoneName)
        #expect(zone.ckZoneID.ownerName == owner)
        #expect(CloudZoneID(zone.ckZoneID) == zone)

        let ckZone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: owner)
        #expect(CloudZoneID(ckZone).ckZoneID == ckZone)
        #expect(CloudZoneID(ckZone).ownerName == owner)
    }

    @Test("O mesmo registro em zonas de dono diferente continua sendo dois identificadores")
    func recordIDKeepsZoneOwner() {
        let owner = CloudRecordID(zone: CloudZoneID(name: Self.zoneName), name: "a")
        let guest = CloudRecordID(zone: CloudZoneID(name: Self.zoneName, ownerName: "_dono"), name: "a")
        #expect(owner != guest)
        #expect(CloudRecordID(owner.ckRecordID) == owner)
        #expect(CloudRecordID(guest.ckRecordID) == guest)
        #expect(owner.ckRecordID != guest.ckRecordID)
    }

    // MARK: Ida e volta de cada tipo de registro

    @Test(
        "Cartão com todos os campos: a ida e volta devolve os mesmos campos, tipo e nome, e o cartão lido é o mesmo",
        arguments: ItemKind.allCases)
    func cardRoundTrip(kind: ItemKind) throws {
        let item = SyncFixtures.fullItem(kind: kind)
        let record = try SyncFixtures.cardRecord(item, layer: 3.5)

        let back = try roundTrip(record)

        #expect(back.id == record.id)
        #expect(back.type == CloudSchema.RecordType.card.rawValue)
        #expect(back.fields == record.fields)
        #expect(try CardRecordMapping.card(from: back) == .card(SharedFieldPolicy.shared(item), layer: 3.5))
    }

    @Test("Texto livre, com e sem tamanho: a ida e volta devolve os mesmos campos e o mesmo texto", arguments: [true, false])
    func freeTextRoundTrip(withSize: Bool) throws {
        let text = BoardFreeText(
            id: UUID(), text: "Texto solto\ncom duas linhas", position: BoardPoint(x: -4.5, y: 90.25),
            createdAt: SyncFixtures.fractionalDate, size: withSize ? BoardSize(width: 320.5, height: 48.25) : nil)
        let record = SyncFixtures.record(.freeText, name: text.id.uuidString, fields: CardRecordMapping.fields(for: text))

        let back = try roundTrip(record)

        #expect(back.fields == record.fields)
        #expect(back.fields[CloudSchema.Key.width.rawValue] == (withSize ? .double(320.5) : nil))
        #expect(try CardRecordMapping.freeText(from: back) == .freeText(text))
    }

    @Test("Ligação, com e sem cor: a ida e volta devolve os mesmos campos, o tipo e a mesma ligação", arguments: [true, false])
    func connectorRoundTrip(withColor: Bool) throws {
        let connector = BoardConnector(
            id: UUID(), from: UUID(), to: UUID(), head: .both,
            color: withColor ? InkColor(red: 200, green: 30, blue: 30, alpha: 128) : nil, createdAt: SyncFixtures.fractionalDate)
        let record = SyncFixtures.record(.connector, name: connector.id.uuidString, fields: CardRecordMapping.fields(for: connector))

        let back = try roundTrip(record)

        #expect(back.fields == record.fields)
        #expect(back.type == CloudSchema.RecordType.connector.rawValue)
        #expect(back.fields[CloudSchema.Key.color.rawValue] == (withColor ? .string("#C81E1E80") : nil))
        #expect(back.fields[CloudSchema.Key.formatVersion.rawValue] == .int(17), "a versão volta como inteiro")
        #expect(try CardRecordMapping.connector(from: back) == .connector(connector))
    }

    @Test("Mural: o nome e a versão do formato vão e voltam, a versão como inteiro")
    func boardRoundTrip() throws {
        let fields = CardRecordMapping.boardFields(name: "Viagem à Lisboa", board: Board())
        let record = SyncFixtures.record(.mural, name: CloudSchema.muralRecordName, fields: fields)

        let back = try roundTrip(record)

        #expect(back.fields == fields)
        #expect(CardRecordMapping.boardName(from: back) == "Viagem à Lisboa")
        #expect(CardRecordMapping.boardFormatVersion(from: back) == Board().requiredFormatVersion)
    }

    @Test("Arquivo de mídia: o `CKAsset` aponta para o mesmo arquivo e o cartão dono volta")
    func mediaRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CloudKitConversionTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("AAAAAAAA-0000-4000-8000-000000000001.jpg")
        try Data([1, 2, 3]).write(to: file)
        let cardID = UUID()
        let record = SyncFixtures.record(
            .mediaFile, name: file.lastPathComponent, fields: CardRecordMapping.mediaFields(fileURL: file, cardID: cardID))

        let ck = try record.makeCKRecord()
        #expect((ck.object(forKey: CloudSchema.Key.file.rawValue) as? CKAsset)?.fileURL != nil)
        let back = try CloudRecord(ck)

        let media = try #require(CardRecordMapping.mediaFile(from: back))
        #expect(media.fileName == file.lastPathComponent)
        #expect(media.url.resolvingSymlinksInPath() == file.resolvingSymlinksInPath())
        #expect(CardRecordMapping.mediaCardID(from: back) == cardID)
    }

    @Test("Arquivo sem `fileURL` é erro de conversão")
    func assetWithoutFileIsAnError() {
        #expect(throws: CloudKitConversionError.assetWithoutFile(key: "file")) {
            try CloudValue.asset(fileURL: nil, key: "file")
        }
    }

    // MARK: Campos de sistema

    @Test(
        "Os campos de sistema sobrevivem à ida e volta: o registro desarquivado tem o mesmo nome, tipo e zona",
        arguments: [CKCurrentUserDefaultName, "_convidado"])
    func systemFieldsSurvive(owner: String) throws {
        let original = ckRecord(.card, owner: owner)
        set(original, "title", "Olá" as NSString)

        let cloud = try CloudRecord(original)
        #expect(cloud.systemFields != nil)
        #expect(cloud.id.zone.ownerName == owner)

        let again = try cloud.makeCKRecord()
        #expect(again.recordID == original.recordID)
        #expect(again.recordType == original.recordType)
        #expect(again.recordID.zoneID.ownerName == owner)
    }

    @Test("Sem campos de sistema o envio parte de um registro novo, com o mesmo nome e tipo")
    func recordWithoutSystemFieldsIsNew() throws {
        let record = SyncFixtures.record(.freeText, name: UUID().uuidString, fields: ["text": .string("a")])

        let ck = try record.makeCKRecord()

        #expect(ck.recordID == record.id.ckRecordID)
        #expect(ck.recordType == "FreeText")
        #expect(ck.recordChangeTag == nil)
        #expect(ck.changedKeys() == ["text"])
    }

    @Test("Campos de sistema ilegíveis são erro de conversão, não um registro novo")
    func invalidSystemFieldsAreAnError() {
        let record = CloudRecord(id: SyncFixtures.record(.card, name: "a", fields: [:]).id, type: "Card", systemFields: Data([1, 2, 3]))
        #expect(throws: CloudKitConversionError.invalidSystemFields) { try record.makeCKRecord() }
    }

    @Test("Um registro que nunca foi ao servidor não tem criador")
    func creatorIsNilForLocalRecord() throws {
        #expect(try CloudRecord(ckRecord()).creatorUserRecordName == nil)
    }

    // MARK: Chaves e tipos

    @Test("Chave desconhecida (de um app mais novo) é ignorada, e as conhecidas passam")
    func unknownKeyIsIgnored() throws {
        let record = ckRecord()
        set(record, "title", "Conhecido" as NSString)
        set(record, "campoDoAppNovo", "futuro" as NSString)
        set(record, "outroCampo", Date() as NSDate)

        #expect(try CloudRecord(record).fields == ["title": .string("Conhecido")])
    }

    @Test("Chave conhecida com tipo que o Buvard não usa (data, referência, lista) é erro de conversão")
    func unsupportedTypeIsAnError() {
        let reference = CKRecord.Reference(recordID: ckRecord().recordID, action: .none)
        let values: [(key: String, value: any CKRecordValue)] = [
            ("x", Date() as NSDate), ("parentID", reference), ("tag", ["a", "b"] as NSArray),
        ]
        for (key, value) in values {
            let record = ckRecord()
            set(record, key, value)
            #expect(throws: CloudKitConversionError.unsupportedFieldType(key: key)) { try CloudRecord(record) }
        }
    }

    @Test("Número: a tabela de chaves decide entre inteiro e Double, não o valor")
    func numbersFollowTheKeyTable() throws {
        let record = ckRecord()
        set(record, "x", NSNumber(value: Int64(7)))
        set(record, "layer", NSNumber(value: 2))
        set(record, "createdAt", NSNumber(value: Int64(779_000_000)))
        set(record, "formatVersion", NSNumber(value: Int64(11)))

        let fields = try CloudRecord(record).fields

        #expect(fields["x"] == .double(7))
        #expect(fields["layer"] == .double(2))
        #expect(fields["createdAt"] == .double(779_000_000))
        #expect(fields["formatVersion"] == .int(11))
    }

    @Test("Inteiro guardado como Double volta inteiro; com parte fracionária o valor passa como veio")
    func integerKeyWithDouble() throws {
        let whole = ckRecord()
        set(whole, "formatVersion", NSNumber(value: 11.0))
        #expect(try CloudRecord(whole).fields["formatVersion"] == .int(11))

        let fractional = ckRecord()
        set(fractional, "formatVersion", NSNumber(value: 11.5))
        #expect(try CloudRecord(fractional).fields["formatVersion"] == .double(11.5))
    }

    @Test("Valor de tipo errado para a chave passa como veio, e quem o recusa é o mapeamento do cartão")
    func wrongTypeForKeyPassesThrough() throws {
        let record = try SyncFixtures.cardRecord(SyncFixtures.fullItem(kind: .sticky)).makeCKRecord()
        set(record, "x", "texto" as NSString)
        set(record, "title", NSNumber(value: Int64(5)))

        let cloud = try CloudRecord(record)

        #expect(cloud.fields["x"] == .string("texto"))
        #expect(cloud.fields["title"] == .int(5))
        #expect(throws: CardRecordMappingError.self) { try CardRecordMapping.card(from: cloud) }
    }

    @Test("Registro recusa link não web e URL incompatível com o app")
    func cardLinksAreValidatedOnCloudKitRead() throws {
        let link = BoardItem(kind: .link, title: "Link", link: LinkInfo(url: try #require(URL(string: "https://example.com"))))
        var invalidURL = try SyncFixtures.cardRecord(link)
        invalidURL.fields[CloudSchema.Key.link.rawValue] = .data(
            try SyncJSON.encode(LinkInfo(url: try #require(URL(string: "file:///tmp/arquivo")))))
        #expect(throws: CardRecordMappingError.self) { try CardRecordMapping.card(from: invalidURL) }

        var mismatchedAppLink = try SyncFixtures.cardRecord(SyncFixtures.fullItem(kind: .appLink))
        let appLink = AppLinkSnapshot(app: .notes, url: try #require(URL(string: "file:///tmp/nota")), title: "Nota")
        mismatchedAppLink.fields[CloudSchema.Key.appLink.rawValue] = .data(try SyncJSON.encode(appLink))
        #expect(throws: CardRecordMappingError.self) { try CardRecordMapping.card(from: mismatchedAppLink) }
    }

    // MARK: Campo removido

    @Test("Campo que o registro daqui perdeu é gravado como `nil`; os outros e as chaves de app mais novo ficam")
    func removedFieldBecomesNil() throws {
        let item = SyncFixtures.fullItem(kind: .sticky)
        let sent = try SyncFixtures.cardRecord(item)
        // O registro como o servidor o devolve: campos de sistema, os campos do cartão e uma chave de app mais novo.
        let server = try sent.makeCKRecord()
        set(server, "campoDoAppNovo", "futuro" as NSString)
        var cloud = try CloudRecord(server)
        cloud.fields["caption"] = nil
        cloud.fields["parentID"] = nil

        let resent = try cloud.makeCKRecord()

        #expect(resent.object(forKey: "caption") == nil)
        #expect(resent.object(forKey: "parentID") == nil)
        #expect(resent.changedKeys().contains("caption"))
        #expect(resent.changedKeys().contains("parentID"))
        #expect(!resent.changedKeys().contains("campoDoAppNovo"))
        #expect(resent.object(forKey: "title") as? String == item.title)
    }

    @Test("Registro novo não leva campos `nil`: não há o que apagar no servidor")
    func newRecordHasNoNilFields() throws {
        let record = SyncFixtures.record(.card, name: UUID().uuidString, fields: ["title": .string("a")])

        let ck = try record.makeCKRecord()

        #expect(ck.changedKeys() == ["title"])
    }

    @Test("As chaves de cada tipo de registro cobrem os campos que o mapeamento produz")
    func recordTypeKeysCoverTheMapping() throws {
        let allCardKeys = Set(try CardRecordMapping.fields(for: SyncFixtures.fullItem(kind: .sticky), layer: 1).keys)
        #expect(allCardKeys == Set(CloudSchema.RecordType.card.keys.map(\.rawValue)))

        let freeText = BoardFreeText(
            id: UUID(), text: "a", position: BoardPoint(x: 1, y: 2), createdAt: SyncFixtures.fractionalDate,
            size: BoardSize(width: 10, height: 20), alignment: .leading)
        #expect(Set(CardRecordMapping.fields(for: freeText).keys) == Set(CloudSchema.RecordType.freeText.keys.map(\.rawValue)))

        let connector = BoardConnector(from: UUID(), to: UUID(), color: InkColor(red: 1, green: 2, blue: 3))
        #expect(Set(CardRecordMapping.fields(for: connector).keys) == Set(CloudSchema.RecordType.connector.keys.map(\.rawValue)))

        let board = CardRecordMapping.boardFields(name: "a", board: Board())
        #expect(Set(board.keys) == Set(CloudSchema.RecordType.mural.keys.map(\.rawValue)))

        let media = CardRecordMapping.mediaFields(fileURL: URL(filePath: "/tmp/a.jpg"), cardID: UUID())
        #expect(Set(media.keys) == Set(CloudSchema.RecordType.mediaFile.keys.map(\.rawValue)))
    }

    // MARK: Erros do CloudKit

    private func failure(_ code: CKError.Code, userInfo: [String: Any] = [:]) -> SyncSaveFailure {
        let record = ckRecord()
        return CloudKitMapping.saveFailure(for: CKError(code, userInfo: userInfo), recordID: record.recordID)
    }

    @Test("Conflito de gravação: traz a versão do servidor, já convertida")
    func serverRecordChangedBecomesConflict() throws {
        let server = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        set(server, "title", "do servidor" as NSString)

        let result = CloudKitMapping.saveFailure(
            for: CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: server]), recordID: server.recordID)

        #expect(result == .conflict(serverRecord: try CloudRecord(server)))
    }

    @Test("Conflito cuja versão do servidor não converte, ou não veio, vira erro com a mensagem de registro ilegível")
    func unreadableServerRecordBecomesOther() {
        let server = ckRecord()
        set(server, "x", Date() as NSDate)
        let id = CloudRecordID(server.recordID)

        let unreadable = CloudKitMapping.saveFailure(
            for: CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: server]), recordID: server.recordID)
        #expect(unreadable == .other(id, "registro do servidor ilegível"))

        let missing = CloudKitMapping.saveFailure(for: CKError(.serverRecordChanged), recordID: server.recordID)
        guard case .other(id, _) = missing else {
            Issue.record("esperava .other, veio \(missing)")
            return
        }
    }

    @Test("Os outros erros viram o caso correspondente do coordenador")
    func otherErrorsMapToCases() {
        let record = ckRecord()
        let id = CloudRecordID(record.recordID)
        let expected: [(CKError.Code, SyncSaveFailure)] = [
            (.unknownItem, .unknownItem(id)),
            (.zoneNotFound, .zoneMissing(id.zone)),
            (.userDeletedZone, .zoneErasedByUser(id.zone)),
            (.quotaExceeded, .quotaExceeded(id)),
            (.permissionFailure, .permission(id)),
            (.networkFailure, .other(id, "erro do iCloud (código \(CKError.Code.networkFailure.rawValue))")),
            (.limitExceeded, .other(id, "erro do iCloud (código \(CKError.Code.limitExceeded.rawValue))")),
        ]
        for (code, failure) in expected {
            #expect(CloudKitMapping.saveFailure(for: CKError(code), recordID: record.recordID) == failure, "código \(code.rawValue)")
        }
    }

    @Test(
        "Motivo da zona apagada: no banco compartilhado é sempre acesso perdido; no privado, apagada ou dados apagados do iCloud",
        arguments: [
            (CloudDatabaseScope.shared, CKDatabase.DatabaseChange.Deletion.Reason.deleted, BoardRemovalReason.accessRevoked),
            (.shared, .purged, .accessRevoked),
            (.shared, .encryptedDataReset, .accessRevoked),
            (.private, .deleted, .zoneDeleted),
            (.private, .purged, .cloudDataErased),
            (.private, .encryptedDataReset, .cloudDataErased),
        ])
    func removalReasonByScope(
        scope: CloudDatabaseScope, reason: CKDatabase.DatabaseChange.Deletion.Reason, expected: BoardRemovalReason
    ) {
        #expect(CloudKitMapping.removalReason(for: reason, in: scope) == expected)
    }

    @Test(
        "Zona que a busca completa não acha: dados apagados do iCloud pela pessoa deixam o mural no Mac",
        arguments: [
            (CloudDatabaseScope.private, CKError.Code.userDeletedZone, BoardRemovalReason.cloudDataErased),
            (.private, .zoneNotFound, .zoneDeleted),
            (.shared, .userDeletedZone, .accessRevoked),
            (.shared, .zoneNotFound, .accessRevoked),
        ])
    func removalReasonForMissingZone(scope: CloudDatabaseScope, code: CKError.Code, expected: BoardRemovalReason) {
        #expect(CloudKitMapping.removalReason(forMissingZone: code, in: scope) == expected)
    }

    // MARK: Resultado de envio e de busca

    @Test("Envio: os aceitos levam os campos de sistema, apagar o que já não existe conta como apagado e as zonas são todas as do evento")
    func sendOutcomeTranslatesTheEvent() throws {
        let saved = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        let failed = ckRecord(name: "22222222-2222-3333-4444-555555555555")
        let deleted = ckRecord(name: "33333333-2222-3333-4444-555555555555").recordID
        let gone = ckRecord(name: "44444444-2222-3333-4444-555555555555").recordID
        let refused = ckRecord(name: "55555555-2222-3333-4444-555555555555").recordID

        let outcome = CloudKitMapping.sendOutcome(
            savedRecords: [saved],
            failedSaves: [(failed, CKError(.quotaExceeded))],
            deletedRecordIDs: [deleted],
            failedDeletes: [gone: CKError(.unknownItem), refused: CKError(.permissionFailure)])

        #expect(outcome.saved == [try CloudRecord(saved)])
        #expect(outcome.saved.first?.systemFields != nil)
        #expect(outcome.deleted == [CloudRecordID(deleted), CloudRecordID(gone)])
        #expect(outcome.failures == [.quotaExceeded(CloudRecordID(failed.recordID)), .permission(CloudRecordID(refused))])
        #expect(outcome.zones == [CloudZoneID(name: Self.zoneName)])
        #expect(outcome.refused == [CloudRecordID(failed.recordID), CloudRecordID(refused)])
    }

    @Test("Envio: conflito, registro sumido e zona sumida não entram nos recusados, porque a próxima tentativa muda")
    func progressFailuresAreNotRefused() {
        let record = ckRecord()
        let server = ckRecord(name: record.recordID.recordName)

        let outcome = CloudKitMapping.sendOutcome(
            savedRecords: [],
            failedSaves: [
                (record, CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: server])),
                (ckRecord(), CKError(.unknownItem)),
                (ckRecord(), CKError(.zoneNotFound)),
            ],
            deletedRecordIDs: [],
            failedDeletes: [:])

        #expect(outcome.failures.count == 3)
        #expect(outcome.refused.isEmpty)
    }

    @Test("Envio: falha passageira não é recusa, não vai ao coordenador e fica fora das zonas, para continuar na fila do motor")
    func transientFailuresStayWithTheEngine() {
        let offline = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        let busy = ckRecord(name: "22222222-2222-3333-4444-555555555555").recordID

        let outcome = CloudKitMapping.sendOutcome(
            savedRecords: [],
            failedSaves: [(offline, CKError(.networkUnavailable))],
            deletedRecordIDs: [],
            failedDeletes: [busy: CKError(.zoneBusy)])

        #expect(outcome.failures.isEmpty && outcome.refused.isEmpty && outcome.zones.isEmpty)
        #expect(outcome.retriedByEngine == [.save(CloudRecordID(offline.recordID)), .delete(CloudRecordID(busy))])
        for code in CloudKitMapping.transientErrorCodes {
            #expect(CloudKitMapping.isTransient(CKError(code)), "código \(code.rawValue)")
        }
        #expect(!CloudKitMapping.isTransient(CKError(.quotaExceeded)) && !CloudKitMapping.isTransient(CKError(.permissionFailure)))
    }

    @Test("Envio: lote grande demais e registro que caiu junto com outro voltam à fila do motor, e o lote seguinte vem menor")
    func oversizedAndCollateralFailuresStayWithTheEngine() {
        let big = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        let collateral = ckRecord(name: "22222222-2222-3333-4444-555555555555")
        let collateralDelete = ckRecord(name: "33333333-2222-3333-4444-555555555555").recordID

        let outcome = CloudKitMapping.sendOutcome(
            savedRecords: [],
            failedSaves: [(big, CKError(.limitExceeded)), (collateral, CKError(.batchRequestFailed))],
            deletedRecordIDs: [],
            failedDeletes: [collateralDelete: CKError(.batchRequestFailed)])

        #expect(outcome.failures.isEmpty && outcome.refused.isEmpty)
        #expect(
            outcome.retriedByEngine == [
                .save(CloudRecordID(big.recordID)), .save(CloudRecordID(collateral.recordID)), .delete(CloudRecordID(collateralDelete)),
            ])
        #expect(outcome.exceededRequestLimit)

        let collateralOnly = CloudKitMapping.sendOutcome(
            savedRecords: [], failedSaves: [(collateral, CKError(.batchRequestFailed))], deletedRecordIDs: [], failedDeletes: [:])
        #expect(!collateralOnly.exceededRequestLimit, "só a recusa por tamanho encolhe o lote")
    }

    @Test("Envio: registro que já foi sozinho e passou do tamanho é recusa, sai da fila e não encolhe o lote, para não travar o banco")
    func loneOversizedRecordIsRefused() {
        let big = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        let bigDelete = ckRecord(name: "22222222-2222-3333-4444-555555555555").recordID

        let save = CloudKitMapping.sendOutcome(
            savedRecords: [], failedSaves: [(big, CKError(.limitExceeded))], deletedRecordIDs: [], failedDeletes: [:])
        #expect(save.failures == [.tooLarge(CloudRecordID(big.recordID))])
        #expect(save.refused == [CloudRecordID(big.recordID)] && save.retriedByEngine.isEmpty && !save.exceededRequestLimit)

        let delete = CloudKitMapping.sendOutcome(
            savedRecords: [], failedSaves: [], deletedRecordIDs: [], failedDeletes: [bigDelete: CKError(.limitExceeded)])
        #expect(delete.failures == [.tooLarge(CloudRecordID(bigDelete))])
        #expect(delete.retriedByEngine.isEmpty && !delete.exceededRequestLimit)
    }

    @Test("Lote de envio: cai à metade a cada recusa por tamanho, até 1, e dobra até o máximo a cada envio aceito")
    func batchLimitHalvesAndDoubles() {
        var oversized = CloudKitMapping.SendOutcome()
        oversized.exceededRequestLimit = true
        var accepted = CloudKitMapping.SendOutcome()
        accepted.saved = [CloudRecord(id: CloudRecordID(zone: CloudZoneID(name: Self.zoneName), name: "a"), type: "Card")]
        var refusedOnly = CloudKitMapping.SendOutcome()
        refusedOnly.failures = [.quotaExceeded(CloudRecordID(zone: CloudZoneID(name: Self.zoneName), name: "b"))]
        func next(_ outcome: CloudKitMapping.SendOutcome, _ current: Int) -> Int {
            CloudKitMapping.nextBatchLimit(after: outcome, current: current, maximum: 100)
        }

        // 100 juntos passam do pedido e 50 cabem: uma recusa por lote aceito, sem descer de novo até 1.
        #expect(next(oversized, 100) == 50)
        #expect(next(accepted, 50) == 100)
        #expect(next(oversized, 100) == 50)
        #expect(next(oversized, 1) == 1)
        #expect(next(refusedOnly, 25) == 25)

        var climb = [1]
        while climb.count < 9 { climb.append(next(accepted, climb[climb.count - 1])) }
        #expect(climb == [1, 2, 4, 8, 16, 32, 64, 100, 100])
    }

    @Test("Montar o registro: só cartão grande demais ou registro inválido tiram a pendência; erro de leitura a mantém")
    func recordBuildingErrorsKeepPending() {
        #expect(CloudKitMapping.dropsPendingSave(after: CardRecordMappingError.recordTooLarge(UUID())))
        #expect(CloudKitMapping.dropsPendingSave(after: CardRecordMappingError.invalidRecord("campo")))
        #expect(!CloudKitMapping.dropsPendingSave(after: CocoaError(.fileReadUnknown)))
        #expect(!CloudKitMapping.dropsPendingSave(after: CKError(.networkUnavailable)))
        #expect(!CloudKitMapping.dropsPendingSave(after: CancellationError()))
    }

    @Test("Campos de sistema ilegíveis no envio: o registro vai sem a marca, como novo, com os campos; o servidor responde com conflito")
    func unreadableSystemFieldsAreSentUnmarked() throws {
        let base = SyncFixtures.record(.card, name: UUID().uuidString, fields: ["title": .string("Nota")])
        let broken = CloudRecord(id: base.id, type: base.type, fields: base.fields, systemFields: Data([1, 2, 3]))

        let ck = try CloudKitMapping.recordToSend(broken)

        #expect(ck.recordID == broken.id.ckRecordID)
        #expect(ck.recordType == "Card")
        #expect(ck.recordChangeTag == nil)
        #expect(ck["title"] as? String == "Nota")
        // Com campos de sistema legíveis, o caminho é o de sempre (`makeCKRecord` parte deles).
        let marked = try CloudRecord(ckRecord(name: base.id.name))
        #expect(marked.systemFields != nil)
        #expect(try CloudKitMapping.recordToSend(marked).recordID == marked.id.ckRecordID)
    }

    @Test("Lote de envio: as primeiras 100 adiadas não deixam o lote vazio; ele segue com as seguintes, até o máximo")
    func batchSkipsDeferredSavesInsteadOfComingOutEmpty() async throws {
        let zone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        let ids = (0..<250).map { CKRecord.ID(recordName: String(format: "r%03d", $0), zoneID: zone) }
        let ordered = ids.map { CKSyncEngine.PendingRecordZoneChange.saveRecord($0) }
        let failing = Set(ids.prefix(100))
        let provider: @Sendable (CKRecord.ID) async -> CKRecord? = { id in
            failing.contains(id) ? nil : CKRecord(recordType: "Card", recordID: id)
        }

        // O corte antes de saber o que sai: as 100 primeiras, todas adiadas, dão um lote sem nada.
        let cutFirst = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: Array(ordered.prefix(100)), recordProvider: provider)
        #expect(cutFirst?.recordsToSave.isEmpty ?? true)

        let chosen = await CloudKitMapping.nextBatch(from: ordered, limit: 100, record: provider)
        #expect(chosen.changes.count == 100)
        #expect(Set(chosen.records.keys) == Set(ids[100..<200]))
        let batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: chosen.changes) { chosen.records[$0] }
        #expect(batch?.recordsToSave.map(\.recordID) == Array(ids[100..<200]))
    }

    @Test("Lote de envio: apagamentos entram sem pedir registro e contam no máximo; sem nada que saia, o lote é vazio")
    func batchCountsDeletesAndCanBeEmpty() async throws {
        let zone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        let ids = (0..<5).map { CKRecord.ID(recordName: "d\($0)", zoneID: zone) }
        let deletes = ids.map { CKSyncEngine.PendingRecordZoneChange.deleteRecord($0) }
        let chosen = await CloudKitMapping.nextBatch(from: deletes, limit: 3) { _ in
            Issue.record("apagamento não pede registro")
            return nil
        }
        #expect(chosen.changes.count == 3 && chosen.records.isEmpty)

        let none = await CloudKitMapping.nextBatch(from: ids.map { .saveRecord($0) }, limit: 3) { _ in nil }
        #expect(none.changes.isEmpty)
    }

    @Test("Busca: o registro que não converte fica de fora da leva e os outros seguem; as zonas são as do que seguiu")
    func fetchOutcomeSkipsUnreadableRecords() throws {
        let good = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        set(good, "title", "bom" as NSString)
        let bad = ckRecord(name: "22222222-2222-3333-4444-555555555555")
        set(bad, "x", Date() as NSDate)
        let removed = ckRecord(name: "33333333-2222-3333-4444-555555555555").recordID

        let outcome = CloudKitMapping.fetchOutcome(
            modifications: [bad, good], deletions: [(recordID: removed, recordType: CloudSchema.RecordType.card.rawValue)])

        #expect(outcome.saved == [try CloudRecord(good)])
        #expect(outcome.deleted == [CloudRecordID(removed)])
        #expect(outcome.zones == [CloudZoneID(name: Self.zoneName)])
    }

    @Test("Busca só com registros ilegíveis não declara nenhuma zona, para não apagar as pendências dela")
    func fetchOutcomeWithOnlyUnreadableRecordsHasNoZones() {
        let bad = ckRecord()
        set(bad, "x", Date() as NSDate)

        let outcome = CloudKitMapping.fetchOutcome(modifications: [bad], deletions: [])

        #expect(outcome.saved.isEmpty && outcome.deleted.isEmpty && outcome.zones.isEmpty)
    }

    // MARK: Convite

    /// O convite de uma zona, criado sem conta, só com o título. O CloudKit põe quem o cria como dono e como usuário atual, e esse
    /// único participante é o dono: sem o `participants` do resumo o dono não aparece.
    private func ckShare(title: String? = nil, owner: String = CKCurrentUserDefaultName) -> CKShare {
        let share = CKShare(recordZoneID: CKRecordZone.ID(zoneName: Self.zoneName, ownerName: owner))
        if let title { share[CKShare.SystemFieldKey.title] = title as NSString }
        return share
    }

    @Test("O convite da zona vai para os convites da leva, não para os registros, e o cartão da mesma leva segue normal")
    func shareIsSeparatedFromTheBoardRecords() throws {
        let card = ckRecord(name: "11111111-2222-3333-4444-555555555555")
        set(card, "title", "bom" as NSString)
        let share = ckShare(title: "Casa")
        #expect(share.recordType == CKRecord.SystemType.share)
        #expect(share.recordID.recordName == CKRecordNameZoneWideShare)

        let outcome = CloudKitMapping.fetchOutcome(modifications: [share, card], deletions: [])

        #expect(outcome.saved == [try CloudRecord(card)], "o convite não vira registro do mural, nem ilegível")
        #expect(outcome.deleted.isEmpty)
        #expect(
            outcome.shares == [
                ShareSummary(
                    zone: CloudZoneID(name: Self.zoneName), title: "Casa", currentUserPermission: .owner,
                    ownerUserRecordName: CKCurrentUserDefaultName)
            ])
        #expect(outcome.zones == [CloudZoneID(name: Self.zoneName)], "só a zona do cartão: o convite não declara zona")
    }

    @Test("Só o convite na leva: nada segue para o coordenador, e nenhuma zona é declarada")
    func aBatchWithOnlyTheShareHasNothingForTheCoordinator() {
        let outcome = CloudKitMapping.fetchOutcome(modifications: [ckShare(title: "Casa")], deletions: [])

        #expect(outcome.saved.isEmpty && outcome.deleted.isEmpty && outcome.zones.isEmpty)
        #expect(outcome.shares.count == 1)
    }

    @Test("Convite sem título, e do lado do convidado: a zona leva o dono como veio")
    func shareKeepsTheZoneOwnerAndMissingTitle() {
        let outcome = CloudKitMapping.fetchOutcome(modifications: [ckShare(owner: "_dono")], deletions: [])

        #expect(
            outcome.shares == [
                ShareSummary(
                    zone: CloudZoneID(name: Self.zoneName, ownerName: "_dono"), currentUserPermission: .owner,
                    ownerUserRecordName: CKCurrentUserDefaultName)
            ])
        #expect(outcome.shares.first?.title == nil && outcome.shares.first?.url == nil)
    }

    @Test("Registro de tipo de convite que não chega como CKShare sai da leva e não vira aviso nem resumo")
    func shareTypedRecordWithoutShareClassIsDropped() {
        let plain = CKRecord(
            recordType: CKRecord.SystemType.share,
            recordID: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: CKRecordZone.ID(zoneName: Self.zoneName)))

        let outcome = CloudKitMapping.fetchOutcome(modifications: [plain], deletions: [])

        #expect(outcome == CloudKitMapping.FetchOutcome())
    }

    @Test("Apagar o convite vira um resumo apagado da zona, e o apagamento de um registro do mural continua em `deleted`")
    func shareDeletionBecomesADeletedSummary() {
        let zone = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: "_dono")
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
        let cardID = CKRecord.ID(recordName: "33333333-2222-3333-4444-555555555555", zoneID: zone)

        let outcome = CloudKitMapping.fetchOutcome(
            modifications: [],
            deletions: [(recordID: shareID, recordType: CKRecord.SystemType.share), (recordID: cardID, recordType: "Card")])

        #expect(outcome.shares == [ShareSummary(zone: CloudZoneID(zone), isDeleted: true)])
        #expect(outcome.deleted == [CloudRecordID(cardID)])
        #expect(outcome.zones == [CloudZoneID(zone)])
    }

    @Test("O apagamento do convite também é reconhecido pelo nome do registro, se o tipo vier vazio")
    func shareDeletionIsRecognizedByTheRecordName() {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: CKRecordZone.ID(zoneName: Self.zoneName))

        let outcome = CloudKitMapping.fetchOutcome(modifications: [], deletions: [(recordID: shareID, recordType: "")])

        #expect(outcome.shares == [ShareSummary(zone: CloudZoneID(name: Self.zoneName), isDeleted: true)])
        #expect(outcome.deleted.isEmpty)
    }

    @Test("A busca completa remove registros e convites apagados em páginas posteriores")
    func fullFetchDeletionsRemoveEarlierResults() throws {
        let zone = CloudZoneID(name: Self.zoneName)
        let card = CloudRecord(id: CloudRecordID(zone: zone, name: "card"), type: "Card")
        var records = [card]
        var shares = [ShareSummary(zone: zone, title: "Casa")]

        CloudKitMapping.applyFullFetchDeletions(
            [
                (id: card.id, recordType: "Card"),
                (id: CloudRecordID(zone: zone, name: CKRecordNameZoneWideShare), recordType: ""),
            ],
            records: &records, shares: &shares)

        #expect(records.isEmpty)
        #expect(shares.isEmpty)
    }

    @Test("Sem participante para o usuário atual a permissão é nil")
    func noCurrentParticipantMeansNoPermission() {
        #expect(CloudKitMapping.permission(of: nil) == nil)
    }

    @Test("Convite criado sem conta: quem o cria é o dono e o usuário atual, o nome do dono vem vazio e a lista de convidados não o inclui")
    func shareCreatedWithoutAnAccountListsNoGuests() {
        let share = ckShare(title: "Casa")
        #expect(share.participants.count == 1 && share.participants.first?.role == .owner, "o CloudKit lista o dono entre os participantes")

        let summary = ShareSummary(share)

        #expect(summary.currentUserPermission == .owner)
        #expect(summary.participants.isEmpty, "o dono fica de fora")
        #expect(summary.ownerDisplayName == nil, "componentes de nome vazios não viram nome")
        #expect(!summary.isDeleted)
    }

    @Test("O acesso de quem tem o link vem do CKShare: sem link é nenhum, e ver e editar passam")
    func publicPermissionMapsFromTheShare() {
        let share = ckShare(title: "Casa")
        #expect(ShareSummary(share).publicPermission == .none)
        share.publicPermission = .readOnly
        #expect(ShareSummary(share).publicPermission == .readOnly)
        share.publicPermission = .readWrite
        #expect(ShareSummary(share).publicPermission == .readWrite)
    }

    @Test("O resumo do convite copia o nome do registro de usuário do dono, como o CloudKit o dá")
    func shareSummaryCopiesTheOwnerUserRecordName() {
        let share = ckShare(title: "Casa", owner: "_dono")

        let summary = ShareSummary(share)

        #expect(summary.ownerUserRecordName == share.owner.userIdentity.userRecordID?.recordName)
        #expect(summary.ownerUserRecordName == CKCurrentUserDefaultName, "convite criado aqui: marcador padrão no lugar do nome real")
    }

    @Test("Permissão do usuário atual: o dono vale como dono, o participante vale a permissão dele e sem permissão conhecida é nil")
    func currentUserPermissionFollowsRoleAndPermission() {
        let owner = CKShare.ParticipantRole.owner
        let guest = CKShare.ParticipantRole.privateUser
        let expected: [(CKShare.ParticipantRole, CKShare.ParticipantPermission, BoardCloudInfo.Permission?)] = [
            (owner, .readWrite, .owner), (owner, .unknown, .owner),
            (guest, .readWrite, .readWrite), (guest, .readOnly, .readOnly), (guest, .none, nil), (guest, .unknown, nil),
        ]
        for (role, permission, result) in expected {
            let mapped = CloudKitMapping.permission(role: role, permission: permission)
            #expect(mapped == result, "papel \(role.rawValue), permissão \(permission.rawValue)")
        }
    }

    @Test("Permissão do CloudKit para a do app: editar e ver passam, e sem permissão conhecida não há equivalente")
    func participantPermissionMapsToTheAppVocabulary() {
        #expect(BoardCloudInfo.Permission(CKShare.ParticipantPermission.readWrite) == .readWrite)
        #expect(BoardCloudInfo.Permission(CKShare.ParticipantPermission.readOnly) == .readOnly)
        #expect(BoardCloudInfo.Permission(CKShare.ParticipantPermission.none) == nil)
        #expect(BoardCloudInfo.Permission(CKShare.ParticipantPermission.unknown) == nil)
    }

    @Test("Nome para mostrar: sem componentes ou com componentes vazios é nil; com nome e sobrenome traz os dois")
    func displayNameFromNameComponents() {
        #expect(CloudKitMapping.displayName(from: nil) == nil)
        #expect(CloudKitMapping.displayName(from: PersonNameComponents()) == nil)

        var components = PersonNameComponents()
        components.givenName = "Ana"
        components.familyName = "Silva"
        let name = CloudKitMapping.displayName(from: components)
        #expect(name?.contains("Ana") == true && name?.contains("Silva") == true)
    }

    @Test("A pendência vai e volta entre o coordenador e o `CKSyncEngine`")
    func pendingChangeRoundTrip() {
        let id = CloudRecordID(zone: CloudZoneID(name: Self.zoneName, ownerName: "_dono"), name: UUID().uuidString)
        for change in [PendingChange.save(id), .delete(id)] {
            #expect(PendingChange(change.engineChange) == change)
        }
        #expect(PendingChange.save(id).engineChange == .saveRecord(id.ckRecordID))
        #expect(PendingChange.delete(id).engineChange == .deleteRecord(id.ckRecordID))
    }

    // MARK: Adoção

    @Test("Zona nova: no banco privado o mural é do dono; no compartilhado, só ver até o convite; zona que não é de mural fica de fora")
    func adoptionInfoDependsOnTheDatabase() {
        let boardZone = CloudZoneID(name: CloudSchema.zoneName(for: BoardID()), ownerName: "_dono")
        let ownZone = CloudZoneID(name: CloudSchema.zoneName(for: BoardID()))

        let own = CloudKitMapping.adoptionInfo(for: ownZone, scope: .private)
        #expect(own?.database == .private && own?.permission == .owner && own?.zoneOwnerName == CloudZoneID.defaultOwnerName)
        let received = CloudKitMapping.adoptionInfo(for: boardZone, scope: .shared)
        #expect(received?.database == .shared && received?.permission == .readOnly && received?.zoneOwnerName == "_dono")
        #expect(CloudKitMapping.adoptionInfo(for: CloudZoneID(name: "_defaultZone"), scope: .private) == nil)
        #expect(CloudKitMapping.adoptionInfo(for: CloudZoneID(name: "outra-zona"), scope: .shared) == nil)
    }

    @Test("Busca sem as zonas recusadas: todas viram todas menos elas, a lista de exclusão soma, e a lista explícita perde as recusadas")
    func fetchScopeLeavesDeclinedZonesOut() {
        let a = CKRecordZone.ID(zoneName: "mural-A", ownerName: CKCurrentUserDefaultName)
        let b = CKRecordZone.ID(zoneName: "mural-B", ownerName: CKCurrentUserDefaultName)
        let c = CKRecordZone.ID(zoneName: "mural-C", ownerName: CKCurrentUserDefaultName)

        #expect(CloudKitMapping.fetchScope(.all, excluding: []) == .all)
        #expect(CloudKitMapping.fetchScope(.all, excluding: [b, a]) == .allExcluding([a, b]))
        #expect(CloudKitMapping.fetchScope(.allExcluding([c]), excluding: [a]) == .allExcluding([a, c]))
        #expect(CloudKitMapping.fetchScope(.zoneIDs([a, b, c]), excluding: [b]) == .zoneIDs([a, c]))
    }

    // MARK: Fila do motor

    @Test("Trocar as pendências: sai o que o coordenador não devolveu e entra o que é novo, sem tocar nas outras zonas")
    func pendingReplacementSwapsTheChangesOfTheZones() {
        let first = CloudZoneID(name: "mural-A")
        let second = CloudZoneID(name: "mural-B")
        let kept = PendingChange.save(CloudRecordID(zone: first, name: "um"))
        let dropped = PendingChange.save(CloudRecordID(zone: first, name: "dois"))
        let elsewhere = PendingChange.save(CloudRecordID(zone: second, name: "tres"))
        let added = PendingChange.delete(CloudRecordID(zone: first, name: "quatro"))

        let replacement = CloudKitMapping.pendingReplacement(current: [kept, dropped, elsewhere], in: [first], with: [kept, added])

        #expect(replacement.stale == [dropped])
        #expect(replacement.new == [added])
        let unchanged = CloudKitMapping.pendingReplacement(current: [kept], in: [first], with: [kept])
        #expect(unchanged.stale.isEmpty && unchanged.new.isEmpty, "o que já está na fila não é refeito")
    }

    @Test("O apagamento do convite da zona (a saída do convidado) não sai com a troca; sai se o servidor o aceitou ou a zona acabou")
    func pendingReplacementKeepsTheZoneShareDeletion() {
        let zone = CloudZoneID(name: "mural-A", ownerName: "_dono")
        let leaving = PendingChange.delete(CloudKitMapping.zoneShareRecordID(in: zone))
        let ordinary = PendingChange.delete(CloudRecordID(zone: zone, name: "cartao"))
        let otherZone = CloudZoneID(name: "mural-B", ownerName: "_dono")
        let otherLeaving = PendingChange.delete(CloudKitMapping.zoneShareRecordID(in: otherZone))

        // O coordenador não conhece a saída: devolver nada tira o apagamento comum da fila e deixa a saída.
        let swapped = CloudKitMapping.pendingReplacement(current: [leaving, ordinary], in: [zone], with: [])
        #expect(swapped.stale == [ordinary])
        #expect(swapped.new.isEmpty)

        // O servidor aceitou o apagamento, ou a zona foi apagada: agora ele sai. A saída de outra zona fica.
        let settled = CloudKitMapping.pendingReplacement(
            current: [leaving, ordinary, otherLeaving], in: [zone, otherZone], with: [], settled: [leaving.recordID])
        #expect(settled.stale == [leaving, ordinary])
        let otherZoneOnly = CloudKitMapping.pendingReplacement(current: [leaving, otherLeaving], in: [zone], with: [], settled: [])
        #expect(otherZoneOnly.stale.isEmpty, "a saída de outra zona nem entra na troca")
    }

    @Test("Pendência que entrou na fila enquanto o motor esperava o coordenador não sai na troca; só sai a que já estava antes")
    func pendingReplacementKeepsWhatArrivedDuringTheWait() {
        let zone = CloudZoneID(name: "mural-A")
        let old = PendingChange.save(CloudRecordID(zone: zone, name: "antiga"))
        let gone = PendingChange.save(CloudRecordID(zone: zone, name: "ja-saiu"))
        let arrived = PendingChange.save(CloudRecordID(zone: zone, name: "editada-na-espera"))
        let returned = PendingChange.delete(CloudRecordID(zone: zone, name: "devolvida"))

        let replacement = CloudKitMapping.pendingReplacement(
            current: [old, arrived], before: [old, gone], in: [zone], with: [returned])

        #expect(replacement.stale == [old], "a edição gravada durante a espera fica, e o que já saiu da fila não sai de novo")
        #expect(replacement.new == [returned])
    }

    @Test("No mesmo registro, a pendência que entrou na fila durante a espera vence a que o coordenador devolveu, nos dois sentidos")
    func pendingReplacementLetsWhatArrivedWinOnTheSameRecord() {
        let zone = CloudZoneID(name: "mural-A")
        let card = CloudRecordID(zone: zone, name: "cartao")
        // O motor guarda uma mudança por registro, e a última acrescentada vence: o apagamento da pessoa tomou o lugar da gravação.
        let deleted = CloudKitMapping.pendingReplacement(current: [.delete(card)], before: [.save(card)], in: [zone], with: [.save(card)])
        #expect(deleted.stale.isEmpty && deleted.new.isEmpty, "a gravação lida antes do apagamento o desfaria")
        // O contrário: o coordenador leu o mural sem o cartão, e a pessoa o trouxe de volta durante a espera.
        let restored = CloudKitMapping.pendingReplacement(
            current: [.save(card)], before: [.delete(card)], in: [zone], with: [.delete(card)])
        #expect(restored.stale.isEmpty && restored.new.isEmpty, "o apagamento lido antes da volta do cartão a desfaria")
    }

    @Test("O apagamento do convite tem o nome do registro de convite da zona, e só ele é reconhecido como saída do mural")
    func zoneShareDeletionIsRecognizedByTheShareRecordName() {
        let zone = CloudZoneID(name: "mural-A", ownerName: "_dono")
        let id = CloudKitMapping.zoneShareRecordID(in: zone)

        #expect(id.name == CKRecordNameZoneWideShare && id.zone == zone)
        #expect(PendingChange(PendingChange.delete(id).engineChange)?.isZoneShareDeletion == true)
        #expect(PendingChange.save(id).isZoneShareDeletion == false, "gravar um registro com esse nome não é sair do mural")
        #expect(PendingChange.delete(CloudRecordID(zone: zone, name: "outro")).isZoneShareDeletion == false)
    }
}
#endif
