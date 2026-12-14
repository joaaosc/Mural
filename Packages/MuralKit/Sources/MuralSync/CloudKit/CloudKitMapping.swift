#if DEBUG
import CloudKit
import Foundation
import MuralKit
import os

extension Logger {
    /// O registro do motor de sincronização. Só vão para ele o nome do mural (da zona), o nome do registro, o tipo do evento e o
    /// código do erro; nunca o conteúdo de um cartão.
    static let sync = Logger(subsystem: "com.joaocosta.Mural", category: "Sincronização")
}

/// O convite de um mural (o `CKShare` da zona) sem tipos do CloudKit: o endereço, quem foi convidado e o que esta pessoa pode fazer.
/// O CloudKit grava o convite como um registro dentro da zona compartilhada, mas ele não é parte do mural: nunca segue para a junção
/// (`SyncCore`), só para quem mostra e gerencia o compartilhamento.
public struct ShareSummary: Equatable, Sendable {
    /// Uma pessoa convidada. O dono do mural não entra na lista.
    public struct Participant: Equatable, Sendable {
        /// O nome para mostrar; `nil` quando o iCloud não o deu (quem não está nos contatos pode vir sem nome).
        public var displayName: String?
        /// O nome do registro de usuário no CloudKit, que identifica a pessoa.
        public var userRecordName: String?
        public var permission: BoardCloudInfo.Permission
        /// Só depois de aceitar o convite a pessoa tem acesso; antes é um convite pendente.
        public var isAccepted: Bool

        public init(displayName: String? = nil, userRecordName: String? = nil, permission: BoardCloudInfo.Permission, isAccepted: Bool) {
            self.displayName = displayName
            self.userRecordName = userRecordName
            self.permission = permission
            self.isAccepted = isAccepted
        }
    }

    /// O acesso de quem tem o link, sem tipos do CloudKit.
    public enum PublicPermission: Equatable, Sendable {
        case none, readOnly, readWrite
    }

    /// A zona do mural, como este Mac a vê (o convite mora nela).
    public var zone: CloudZoneID
    public var title: String?
    public var url: URL?
    /// O que esta pessoa pode fazer no mural; `nil` quando o convite não a lista ou o CloudKit não disse. O app não lê este campo
    /// (o papel vem do `cloud` do manifesto); fica porque os testes de conversão e de dois Macs conferem a permissão do convite.
    public var currentUserPermission: BoardCloudInfo.Permission?
    public var ownerDisplayName: String?
    /// O nome do registro de usuário do dono no CloudKit. No Mac do próprio dono o CloudKit pode dar `CKCurrentUserDefaultName` no
    /// lugar do nome real.
    public var ownerUserRecordName: String?
    public var participants: [Participant]
    /// O que qualquer pessoa com o link pode fazer, sem ser convidada. O app só oferece "ver", mas links criados antes (ou por outra
    /// interface) podem estar abertos.
    public var publicPermission: PublicPermission
    /// O convite foi apagado: o dono parou de compartilhar o mural. Os outros campos ficam vazios.
    public var isDeleted: Bool

    public init(
        zone: CloudZoneID,
        title: String? = nil,
        url: URL? = nil,
        currentUserPermission: BoardCloudInfo.Permission? = nil,
        ownerDisplayName: String? = nil,
        ownerUserRecordName: String? = nil,
        participants: [Participant] = [],
        publicPermission: PublicPermission = .none,
        isDeleted: Bool = false
    ) {
        self.zone = zone
        self.title = title
        self.url = url
        self.currentUserPermission = currentUserPermission
        self.ownerDisplayName = ownerDisplayName
        self.ownerUserRecordName = ownerUserRecordName
        self.participants = participants
        self.publicPermission = publicPermission
        self.isDeleted = isDeleted
    }
}

extension ShareSummary {
    /// O resumo de um convite que chegou do CloudKit, ou que a interface de compartilhamento do sistema acabou de gravar. Público
    /// porque o app recebe o `CKShare` dessa interface sem passar pelo motor.
    public init(_ share: CKShare) {
        self.init(
            zone: CloudZoneID(share.recordID.zoneID),
            title: share[CKShare.SystemFieldKey.title] as? String,
            url: share.url,
            currentUserPermission: CloudKitMapping.permission(of: share.currentUserParticipant),
            ownerDisplayName: CloudKitMapping.displayName(from: share.owner.userIdentity.nameComponents),
            ownerUserRecordName: share.owner.userIdentity.userRecordID?.recordName,
            participants: share.participants.filter { $0.role != .owner }.map { Participant($0) },
            publicPermission: PublicPermission(share.publicPermission))
    }
}

extension ShareSummary.PublicPermission {
    /// `.unknown` vale como sem acesso: só o que o CloudKit afirma abre o mural a quem tem o link.
    init(_ permission: CKShare.ParticipantPermission) {
        switch permission {
        case .readOnly: self = .readOnly
        case .readWrite: self = .readWrite
        case .none, .unknown: self = .none
        @unknown default: self = .none
        }
    }
}

extension ShareSummary.Participant {
    init(_ participant: CKShare.Participant) {
        self.init(
            displayName: CloudKitMapping.displayName(from: participant.userIdentity.nameComponents),
            userRecordName: participant.userIdentity.userRecordID?.recordName,
            // Sem permissão conhecida vale o menos que se pode dar: só ver.
            permission: BoardCloudInfo.Permission(participant.permission) ?? .readOnly,
            isAccepted: participant.acceptanceStatus == .accepted)
    }
}

extension BoardCloudInfo.Permission {
    /// A permissão de edição ou de leitura que o CloudKit deu a um participante; `nil` para `.none` e `.unknown`.
    init?(_ permission: CKShare.ParticipantPermission) {
        switch permission {
        case .readWrite: self = .readWrite
        case .readOnly: self = .readOnly
        case .none, .unknown: return nil
        @unknown default: return nil
        }
    }
}

extension PendingChange {
    /// A pendência do `CKSyncEngine`, ou `nil` se for de um tipo que esta build não conhece.
    init?(_ change: CKSyncEngine.PendingRecordZoneChange) {
        switch change {
        case .saveRecord(let id): self = .save(CloudRecordID(id))
        case .deleteRecord(let id): self = .delete(CloudRecordID(id))
        @unknown default: return nil
        }
    }

    var engineChange: CKSyncEngine.PendingRecordZoneChange {
        switch self {
        case .save(let id): .saveRecord(id.ckRecordID)
        case .delete(let id): .deleteRecord(id.ckRecordID)
        }
    }

    /// É o apagamento do convite da zona inteira: o que o convidado envia para sair do mural (`CloudKitSyncEngine.leaveZone(_:)`).
    var isZoneShareDeletion: Bool {
        if case .delete(let id) = self { id.name == CKRecordNameZoneWideShare } else { false }
    }
}

/// As traduções entre o que o `CKSyncEngine` entrega e o que o `BoardSyncCoordinator` recebe. Ficam em funções puras, fora do motor,
/// para serem testadas sem iCloud: o motor em si só as chama e devolve o resultado.
enum CloudKitMapping {
    /// A mensagem de `SyncSaveFailure.other` quando o servidor devolve um registro que não converte.
    static let unreadableServerRecord = "registro do servidor ilegível"

    // MARK: Envio

    /// O resultado de um envio, no vocabulário do coordenador.
    struct SendOutcome: Equatable {
        /// Os registros aceitos, com os campos de sistema que o servidor deu.
        var saved: [CloudRecord] = []
        /// Os registros apagados; apagar o que já não existe (`unknownItem`) conta como apagado.
        var deleted: [CloudRecordID] = []
        var failures: [SyncSaveFailure] = []
        /// O que falhou por um motivo passageiro (`CloudKitMapping.isTransient`): não vai ao coordenador como recusa e continua na fila
        /// do motor, que tenta de novo com a própria espera. Fica fora de `zones`, para a troca de pendências não o tirar da fila.
        var retriedByEngine: Set<PendingChange> = []
        /// O iCloud recusou por tamanho (`limitExceeded`) um lote de mais de um registro: o motor parte os próximos ao meio, como o
        /// CloudKit pede (`nextBatchLimit`).
        var exceededRequestLimit = false

        /// As zonas do que o coordenador recebe do evento (aceitos, apagados e recusas).
        var zones: Set<CloudZoneID> {
            var zones = Set(saved.map(\.id.zone))
            zones.formUnion(deleted.map(\.zone))
            zones.formUnion(failures.map(\.zone))
            return zones
        }

        /// Os registros que o iCloud recusou sem que a recusa mude nada na próxima tentativa (cota, permissão, erro desconhecido):
        /// reenviar na hora só repetiria a recusa, em laço. Voltam na próxima chamada de `add(_:)`.
        var refused: Set<CloudRecordID> {
            var refused = Set<CloudRecordID>()
            for failure in failures {
                switch failure {
                case .quotaExceeded(let id), .permission(let id), .other(let id, _), .tooLarge(let id): refused.insert(id)
                case .conflict, .unknownItem, .zoneMissing, .zoneErasedByUser: break
                }
            }
            return refused
        }
    }

    /// Converte o resultado de um envio. Um registro aceito que não converte fica de fora (a pendência dele continua, e o próximo envio
    /// traz o conflito com a marca nova).
    ///
    /// A recusa por tamanho (`limitExceeded`) só é passageira num lote de mais de um registro, que volta em lotes menores. O registro
    /// que já foi sozinho não cabe em lote nenhum: é recusa (`.tooLarge`), senão ele voltaria à frente da fila (a ordem é fixa) e
    /// travaria o envio de todos os murais do banco.
    static func sendOutcome(
        savedRecords: [CKRecord],
        failedSaves: [(record: CKRecord, error: CKError)],
        deletedRecordIDs: [CKRecord.ID],
        failedDeletes: [CKRecord.ID: CKError]
    ) -> SendOutcome {
        let isAlone = savedRecords.count + failedSaves.count + deletedRecordIDs.count + failedDeletes.count == 1
        func retries(_ error: CKError) -> Bool { isTransient(error) && !(isAlone && error.code == .limitExceeded) }
        // O `limitExceeded` que chega aqui é o de um registro sozinho (o de um lote maior volta à fila).
        func refusal(_ error: CKError, _ recordID: CKRecord.ID) -> SyncSaveFailure {
            error.code == .limitExceeded ? .tooLarge(CloudRecordID(recordID)) : saveFailure(for: error, recordID: recordID)
        }
        var outcome = SendOutcome()
        for record in savedRecords {
            do {
                outcome.saved.append(try CloudRecord(record))
            } catch {
                Logger.sync.error(
                    "Registro aceito sem conversão: \(record.recordID.recordName, privacy: .public) (\(String(describing: error), privacy: .private))"
                )
            }
        }
        outcome.deleted = deletedRecordIDs.map(CloudRecordID.init)
        for failure in failedSaves {
            if retries(failure.error) {
                outcome.retriedByEngine.insert(.save(CloudRecordID(failure.record.recordID)))
            } else {
                outcome.failures.append(refusal(failure.error, failure.record.recordID))
            }
        }
        for (recordID, error) in failedDeletes.sorted(by: { isOrdered($0.key, $1.key) }) {
            if error.code == .unknownItem {
                outcome.deleted.append(CloudRecordID(recordID))
            } else if retries(error) {
                outcome.retriedByEngine.insert(.delete(CloudRecordID(recordID)))
            } else {
                outcome.failures.append(refusal(error, recordID))
            }
        }
        outcome.exceededRequestLimit =
            !isAlone
            && (failedSaves.contains { $0.error.code == .limitExceeded } || failedDeletes.values.contains { $0.code == .limitExceeded })
        return outcome
    }

    /// O tamanho do próximo lote de envio: metade depois de uma recusa por tamanho (até 1), e o dobro (até `maximum`) depois de um
    /// envio que o iCloud aceitou sem ela. Dobrar, e não voltar direto ao máximo, custa no máximo uma recusa por lote aceito; ficar no
    /// tamanho menor faria um mural grande seguir em milhares de pedidos pequenos.
    static func nextBatchLimit(after outcome: SendOutcome, current: Int, maximum: Int) -> Int {
        if outcome.exceededRequestLimit { return max(1, current / 2) }
        return outcome.saved.isEmpty && outcome.deleted.isEmpty ? current : min(maximum, current * 2)
    }

    /// Erros que passam sozinhos (sem rede, servidor ocupado ou fora do ar, limite de pedidos, resposta perdida, conta indisponível
    /// por um momento, operação cancelada): reenviar depois resolve, então a mudança não é recusa nem sai da fila. Tratá-los como
    /// recusa deixaria a mudança parada até a próxima gravação do mural. Também o lote recusado por tamanho (`limitExceeded`, que
    /// volta em lotes menores) e o registro que só caiu junto com outro do mesmo lote (`batchRequestFailed`).
    static let transientErrorCodes: Set<CKError.Code> = [
        .networkFailure, .networkUnavailable, .serviceUnavailable, .zoneBusy, .requestRateLimited, .serverResponseLost,
        .notAuthenticated, .accountTemporarilyUnavailable, .operationCancelled, .limitExceeded, .batchRequestFailed,
    ]

    static func isTransient(_ error: CKError) -> Bool {
        transientErrorCodes.contains(error.code)
    }

    /// Um erro ao montar o registro de uma gravação só tira a pendência da fila se for definitivo: o cartão passa do limite (já virou
    /// aviso do mural) ou o registro guardado é inválido. Os outros (ler o banco de sincronização ou o mural, conta ou disco
    /// indisponível naquele instante) podem passar, e tirar a pendência deixaria a mudança parada até a próxima gravação do mural.
    static func dropsPendingSave(after error: any Error) -> Bool {
        error is CardRecordMappingError
    }

    /// O registro para enviar. Campos de sistema guardados que não se leem de volta não se consertam sozinhos: tratados como erro
    /// passageiro, a pendência ficaria na fila para sempre. O registro vai então sem a marca do servidor, como novo: se o iCloud já
    /// o tem, responde com conflito (`serverRecordChanged`, com a versão dele) e a junção do coordenador grava os campos de sistema
    /// bons; se não tem, ele é criado.
    static func recordToSend(_ record: CloudRecord) throws -> CKRecord {
        do {
            return try record.makeCKRecord()
        } catch CloudKitConversionError.invalidSystemFields {
            Logger.sync.error("Campos de sistema ilegíveis: \(record.id.name, privacy: .public) vai sem a marca do servidor")
            var unmarked = record
            unmarked.systemFields = nil
            return try unmarked.makeCKRecord()
        }
    }

    /// O próximo lote de envio, na ordem dada, com até `limit` pendências: os apagamentos entram direto e cada gravação só se
    /// `record` devolver o registro (que vai junto, para o lote não pedir de novo). Escolher DEPOIS de saber o que sai evita o lote
    /// vazio: com o corte antes, se as primeiras `limit` pendências fossem todas adiadas, o lote não teria nada, o motor encerraria
    /// o envio (e `didSendChanges` esqueceria os adiados) e o envio seguinte escolheria as mesmas, sem nunca chegar às outras.
    static func nextBatch(
        from ordered: [CKSyncEngine.PendingRecordZoneChange], limit: Int,
        record: @Sendable (CKRecord.ID) async -> CKRecord?
    ) async -> (changes: [CKSyncEngine.PendingRecordZoneChange], records: [CKRecord.ID: CKRecord]) {
        var changes: [CKSyncEngine.PendingRecordZoneChange] = []
        var records: [CKRecord.ID: CKRecord] = [:]
        for change in ordered {
            guard changes.count < limit else { break }
            if case .saveRecord(let id) = change {
                guard let saved = await record(id) else { continue }
                records[id] = saved
            }
            changes.append(change)
        }
        return (changes, records)
    }

    /// A recusa do CloudKit no vocabulário do coordenador: conflito (com a versão do servidor), registro sumido, zona sumida, cota,
    /// permissão e o resto. Um conflito cuja versão do servidor não converte ou não veio vira `.other`.
    static func saveFailure(for error: CKError, recordID: CKRecord.ID) -> SyncSaveFailure {
        let id = CloudRecordID(recordID)
        switch error.code {
        case .serverRecordChanged:
            guard let serverRecord = error.serverRecord else { return .other(id, "conflito sem o registro do servidor") }
            do {
                return .conflict(serverRecord: try CloudRecord(serverRecord))
            } catch {
                Logger.sync.error(
                    "Conflito sem conversão: \(recordID.recordName, privacy: .public) (\(String(describing: error), privacy: .private))")
                return .other(id, unreadableServerRecord)
            }
        case .unknownItem:
            return .unknownItem(id)
        case .zoneNotFound:
            return .zoneMissing(id.zone)
        case .userDeletedZone:
            return .zoneErasedByUser(id.zone)
        case .quotaExceeded:
            return .quotaExceeded(id)
        case .permissionFailure:
            return .permission(id)
        default:
            return .other(id, "erro do iCloud (código \(error.code.rawValue))")
        }
    }

    // MARK: Busca

    /// O que uma busca trouxe, no vocabulário do coordenador.
    struct FetchOutcome: Equatable {
        var saved: [CloudRecord] = []
        var deleted: [CloudRecordID] = []
        /// Os convites da leva, os gravados primeiro e os apagados depois (o último de cada zona vale). Não vão ao coordenador: quem
        /// os recebe é o app, pelo `CloudKitSyncEngine.setShareHandler(_:)`.
        var shares: [ShareSummary] = []

        /// As zonas dos registros que seguem para o coordenador: só nelas as pendências do motor são trocadas pelas dele. Os convites
        /// ficam de fora, porque não têm pendência.
        var zones: Set<CloudZoneID> {
            Set(saved.map(\.id.zone)).union(deleted.map(\.zone))
        }
    }

    /// Um registro apagado da zona, com o tipo que ele tinha (`CKSyncEngine.Event.FetchedRecordZoneChanges.deletions`).
    typealias RecordDeletion = (recordID: CKRecord.ID, recordType: CKRecord.RecordType)

    /// Converte o que uma busca trouxe. Registro que não converte fica de fora da leva (e só o nome dele vai ao registro de
    /// diagnóstico), para um registro ilegível não derrubar os outros. Os convites são separados antes (`separatingShares`): o
    /// CloudKit os entrega junto com os registros, e como tipo desconhecido eles viriam como ilegíveis.
    static func fetchOutcome(modifications: [CKRecord], deletions: [RecordDeletion]) -> FetchOutcome {
        var outcome = FetchOutcome()
        let (records, shares) = separatingShares(from: modifications)
        for record in records {
            do {
                outcome.saved.append(try CloudRecord(record))
            } catch {
                Logger.sync.error(
                    "Registro ignorado: \(record.recordID.recordName, privacy: .public) (\(String(describing: error), privacy: .private))")
            }
        }
        let (removed, removedShares) = separatingShareDeletions(from: deletions)
        outcome.deleted = removed.map(CloudRecordID.init)
        outcome.shares = shares + removedShares
        return outcome
    }

    // MARK: Adoção

    /// O `cloud` com que uma zona nova é adotada, ou `nil` se ela não é de mural (a zona padrão, por exemplo). No banco privado o
    /// mural é desta pessoa; no compartilhado, só ver até o convite trazer a permissão de verdade (adotar como "editar" deixaria quem
    /// só pode ver acumular edições que nunca sobem).
    static func adoptionInfo(for zone: CloudZoneID, scope: CloudDatabaseScope) -> BoardCloudInfo? {
        guard CloudSchema.boardID(fromZoneName: zone.name) != nil else { return nil }
        switch scope {
        case .private:
            return BoardCloudInfo(database: .private, zoneName: zone.name, zoneOwnerName: zone.ownerName, permission: .owner)
        case .shared:
            return BoardCloudInfo(database: .shared, zoneName: zone.name, zoneOwnerName: zone.ownerName, permission: .readOnly)
        }
    }

    /// O escopo de busca do motor sem as zonas recusadas, em ordem fixa (pelo nome da zona e do dono).
    static func fetchScope(
        _ scope: CKSyncEngine.FetchChangesOptions.Scope, excluding declined: Set<CKRecordZone.ID>
    ) -> CKSyncEngine.FetchChangesOptions.Scope {
        func ordered(_ zones: Set<CKRecordZone.ID>) -> [CKRecordZone.ID] {
            zones.sorted { ($0.zoneName, $0.ownerName) < ($1.zoneName, $1.ownerName) }
        }
        switch scope {
        case .all:
            return declined.isEmpty ? .all : .allExcluding(ordered(declined))
        case .allExcluding(let excluded):
            return .allExcluding(ordered(Set(excluded).union(declined)))
        case .zoneIDs(let zones):
            return .zoneIDs(zones.filter { !declined.contains($0) })
        @unknown default:
            return scope
        }
    }

    // MARK: Convite

    /// Separa os convites dos registros do mural. O convite tem tipo próprio (`CKRecord.SystemType.share`) e vem na mesma leva, na
    /// busca e na busca completa. Um convite que não chega como `CKShare` não tem como ser resumido: sai da leva do mesmo jeito (não é
    /// registro do mural) e o fato vai ao registro de diagnóstico.
    static func separatingShares(from records: [CKRecord]) -> (records: [CKRecord], shares: [ShareSummary]) {
        var muralRecords: [CKRecord] = []
        var shares: [ShareSummary] = []
        for record in records {
            guard record.recordType == CKRecord.SystemType.share else {
                muralRecords.append(record)
                continue
            }
            if let share = record as? CKShare {
                shares.append(ShareSummary(share))
            } else {
                Logger.sync.error("Convite sem resumo na zona \(record.recordID.zoneID.zoneName, privacy: .public)")
            }
        }
        return (muralRecords, shares)
    }

    static func applyFullFetchDeletions(
        _ deletions: [(id: CloudRecordID, recordType: String)], records: inout [CloudRecord], shares: inout [ShareSummary]
    ) {
        for deletion in deletions {
            records.removeAll { $0.id == deletion.id }
            if deletion.recordType == CKRecord.SystemType.share || deletion.id.name == CKRecordNameZoneWideShare {
                shares.removeAll { $0.zone == deletion.id.zone }
            }
        }
    }

    /// Reconhece o apagamento do convite (o dono parou de compartilhar) entre os registros apagados: pelo tipo da deleção ou pelo nome
    /// do registro de convite da zona. O resto são apagamentos de registros do mural.
    static func separatingShareDeletions(from deletions: [RecordDeletion]) -> (deleted: [CKRecord.ID], shares: [ShareSummary]) {
        var deleted: [CKRecord.ID] = []
        var shares: [ShareSummary] = []
        for deletion in deletions {
            if deletion.recordType == CKRecord.SystemType.share || deletion.recordID.recordName == CKRecordNameZoneWideShare {
                shares.append(ShareSummary(zone: CloudZoneID(deletion.recordID.zoneID), isDeleted: true))
            } else {
                deleted.append(deletion.recordID)
            }
        }
        return (deleted, shares)
    }

    /// A permissão desta pessoa no convite (`CKShare.currentUserParticipant`): dono, ou a permissão do participante; `nil` se ela não
    /// é participante.
    static func permission(of participant: CKShare.Participant?) -> BoardCloudInfo.Permission? {
        participant.flatMap { permission(role: $0.role, permission: $0.permission) }
    }

    static func permission(role: CKShare.ParticipantRole, permission: CKShare.ParticipantPermission) -> BoardCloudInfo.Permission? {
        role == .owner ? .owner : BoardCloudInfo.Permission(permission)
    }

    /// O nome de uma pessoa do convite, no formato da região; `nil` se o iCloud não deu nome.
    static func displayName(from components: PersonNameComponents?) -> String? {
        guard let name = components?.formatted(), !name.isEmpty else { return nil }
        return name
    }

    // MARK: Zona apagada

    /// Por que a zona que a busca completa não achou deixou de existir para este Mac. `userDeletedZone` é a pessoa apagando os
    /// dados do app no iCloud, como `.purged`: o mural é dela e fica no Mac. `zoneNotFound` no privado é o mural apagado em outro Mac.
    static func removalReason(forMissingZone code: CKError.Code, in scope: CloudDatabaseScope) -> BoardRemovalReason {
        guard scope == .private else { return .accessRevoked }
        return code == .userDeletedZone ? .cloudDataErased : .zoneDeleted
    }

    /// Por que a zona apagada deixou de existir para este Mac. No banco compartilhado, toda zona que some é acesso perdido (o dono
    /// apagou, parou de compartilhar ou removeu esta pessoa). No privado, `.deleted` é o dono apagando o mural ou parando de
    /// compartilhá-lo em outro Mac dele, e `.purged` e `.encryptedDataReset` são a pessoa apagando os dados do app no iCloud ou
    /// redefinindo os dados criptografados.
    static func removalReason(
        for reason: CKDatabase.DatabaseChange.Deletion.Reason, in scope: CloudDatabaseScope
    ) -> BoardRemovalReason {
        guard scope == .private else { return .accessRevoked }
        switch reason {
        case .deleted: return .zoneDeleted
        case .purged, .encryptedDataReset: return .cloudDataErased
        @unknown default: return .zoneDeleted
        }
    }

    // MARK: Fila do motor

    /// O registro do convite da zona inteira. Apagá-lo pelo banco compartilhado tira a pessoa do convite: é como o convidado sai do mural.
    static func zoneShareRecordID(in zone: CloudZoneID) -> CloudRecordID {
        CloudRecordID(zone: zone, name: CKRecordNameZoneWideShare)
    }

    /// Como trocar as pendências que o motor tem nas `zones` pelas que o coordenador devolveu (`changes`): o que sai da fila e o que
    /// entra. Só o que mudou, para não reiniciar o que o motor já tem agendado.
    ///
    /// Só sai o que já estava na fila em `before`, quando o motor entregou o evento ao coordenador (`nil`: não houve espera, vale
    /// `current`). Enquanto espera, o motor aceita outras chamadas, e a pendência que uma gravação da pessoa pôs na fila nesse
    /// meio-tempo pode faltar em `changes`: o coordenador pode ter lido o mural antes dela. Pelo mesmo motivo, no mesmo registro, o
    /// que entrou na espera vale sobre o que ele devolveu: o `CKSyncEngine` guarda uma mudança por registro e a última acrescentada
    /// vence, então a gravação lida antes de a pessoa apagar o cartão desfaria o apagamento (e o apagamento lido antes de o cartão
    /// voltar desfaria a volta).
    ///
    /// O apagamento do convite da zona inteira não é do coordenador: quem o põe na fila é o convidado que sai do mural
    /// (`CloudKitSyncEngine.leaveZone(_:)`), depois de o coordenador esquecer o mural, e `changes` nunca o traz. A troca comum o tiraria
    /// da fila antes de ser enviado, e o convidado continuaria no convite. Por isso ele só sai se estiver em `settled`: o servidor já
    /// o aceitou, ou a zona deixou de existir e não há mais o que apagar.
    ///
    /// A pendência que já estava em `before` e foi reposta na espera chega aqui fora de `before` (`PendingSaveBuilds.unrequeued`).
    static func pendingReplacement(
        current: Set<PendingChange>, before: Set<PendingChange>? = nil, in zones: Set<CloudZoneID>, with changes: Set<PendingChange>,
        settled: Set<CloudRecordID> = []
    ) -> (stale: Set<PendingChange>, new: Set<PendingChange>) {
        let queued = before ?? current
        let stale = current.filter { change in
            queued.contains(change) && zones.contains(change.recordID.zone) && !changes.contains(change)
                && (!change.isZoneShareDeletion || settled.contains(change.recordID))
        }
        let arrived = Set(current.subtracting(queued).map(\.recordID))
        return (stale, changes.subtracting(current).filter { !arrived.contains($0.recordID) })
    }

    // MARK: Interno

    /// Ordem fixa: dono, zona e nome do registro.
    private static func isOrdered(_ lhs: CKRecord.ID, _ rhs: CKRecord.ID) -> Bool {
        [lhs.zoneID.ownerName, lhs.zoneID.zoneName, lhs.recordName].lexicographicallyPrecedes([
            rhs.zoneID.ownerName, rhs.zoneID.zoneName, rhs.recordName,
        ])
    }
}
#endif
