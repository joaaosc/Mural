#if DEBUG
import CloudKit
import Foundation
import MuralKit
import os

public enum CloudKitSyncEngineError: Error, Equatable, Sendable {
    /// `start()` ainda não foi chamado.
    case notStarted
    /// Só quem usa o banco privado cria e apaga zonas: o convidado recebe as do dono.
    case notOwner
    /// Só quem usa o banco compartilhado sai de um mural: o dono o apaga ou o tira do iCloud.
    case notGuest
}

/// O papel do `InMemorySyncEngine` com o iCloud de verdade: um `CKSyncEngine` por banco (privado ou compartilhado) que traduz os
/// eventos do CloudKit para chamadas do `BoardSyncCoordinator` e devolve ao motor as pendências que ele manda. Não decide nada: o que
/// enviar, como juntar e o que apagar estão no `SyncCore` e no coordenador; aqui só se convertem tipos (`CloudRecord+CloudKit`,
/// `CloudKitMapping`) e se encaminham eventos.
///
/// **Sem teste automático**: o `CKSyncEngine` não roda sem conta iCloud e container com o entitlement, e a tradução que se pode
/// testar sem eles está em `CloudKitMapping`, com testes. O comportamento real deste tipo (ordem dos eventos, o que o motor tira da
/// fila depois de uma recusa, aceitar convite, trocar de conta) só é conferido na Fase 0, com duas contas.
///
/// **Quem cria o container** é o app, depois de conferir que tem o entitlement de CloudKit: `CKContainer(identifier:)` sem ele encerra
/// o app. Nada aqui cria container, nem o `init`.
///
/// **Pendências**: depois de cada evento que passa pelo coordenador (`fetchedRecordZoneChanges`, `sentRecordZoneChanges`), as
/// pendências do motor nas zonas do evento são trocadas pelas que o coordenador devolveu, como faz o `InMemorySyncEngine`. Só sai
/// o que já estava na fila quando o evento foi entregue ao coordenador: enquanto espera por ele, o motor aceita `add(_:)`, e a
/// gravação feita nesse meio-tempo pode faltar no que ele devolveu. Um
/// registro que o iCloud recusou por cota, permissão ou erro desconhecido não é reenviado na hora (seria um laço de recusas): volta na
/// próxima chamada de `add(_:)`, que o app faz com `BoardSyncCoordinator.pendingChanges(for:)` ao gravar o mural e ao abrir. Uma
/// falha passageira (sem rede, servidor ocupado) não é recusa: a pendência fica na fila e o motor tenta de novo. A troca poupa o apagamento
/// do convite que o convidado põe na fila ao sair do mural (`leaveZone(_:)`), que o coordenador não conhece.
///
/// **Arquivos que chegam**: o `fileURL` de um `CKAsset` buscado só vale durante o evento. O coordenador entrega a
/// `BoardSyncHost.applyRemote`, que copia para `Items/`, antes de `handleEvent` voltar; por isso nada é copiado aqui.
///
/// **Convites**: o `CKShare` da zona compartilhada chega junto dos registros, na busca e na busca completa. Ele não é parte do mural:
/// é separado antes de converter (senão o `SyncCore` o marcaria como ilegível e o mural ganharia um aviso falso) e vai a quem foi
/// ligado por `setShareHandler(_:)`, sem passar pelo coordenador.
///
/// **Regra da Apple**: `handleEvent` não chama `fetchChanges` nem `sendChanges`. Pendências novas entram por `state.add(...)`, que
/// agenda o envio sozinho; só `sendNow()` e `fetchNow()`, chamados de fora, forçam.
public actor CloudKitSyncEngine: CKSyncEngineDelegate {
    /// O tamanho máximo de um lote de envio. O CloudKit recusa pedido com registros demais; o motor chama
    /// `nextRecordZoneChangeBatch` de novo até a fila esvaziar.
    private static let maximumBatchSize = 100
    /// O começo do nome da pasta provisória de cada busca completa, na pasta temporária. O app apaga as que sobram de uma queda.
    public static let fullFetchScratchPrefix = "MuralFullFetch-"

    private let container: CKContainer
    private let scope: CloudDatabaseScope
    private let coordinator: BoardSyncCoordinator
    private let store: SyncMetadataStore
    private var syncEngine: CKSyncEngine?
    /// Quem recebe os convites que as buscas trazem; sem ninguém ligado, eles são descartados.
    private var shareHandler: (@Sendable ([ShareSummary]) -> Void)?
    /// Gravações cujo registro não foi montado neste envio por um erro que pode passar (`CloudKitMapping.dropsPendingSave`): ficam na
    /// fila do motor, mas fora dos lotes até o envio acabar (`didSendChanges`), senão o motor pediria o mesmo lote sem fim.
    private var deferredSaves: Set<CKRecord.ID> = []
    /// As gravações cujo registro o coordenador está montando (`record(for:engine:)`) e as que voltaram à fila na espera. O retrato da
    /// fila de antes da espera (o da troca de pendências) não serve aqui: a gravação reposta é igual à que já estava.
    private var saveBuilds = PendingSaveBuilds()
    /// Um lote deixou de fora uma gravação que ficou na fila pela marca de `saveBuilds`: no fim do envio (`didSendChanges`), um envio
    /// novo é pedido. A documentação de `nextRecordZoneChangeBatch` diz que o motor pede lotes até receber `nil`, e a de
    /// `State.add(pendingRecordZoneChanges:)` que ele agenda um envio quando não há outro agendado; nenhuma garante um envio novo
    /// para a pendência que já estava na fila e não mudou (`add(_:)` não a repete), então a edição esperaria a próxima gravação.
    private var needsSendAfterBatch = false
    private var fetchAfterAdoptionTask: Task<Void, Never>?
    private var sendAfterBatchTask: Task<Void, Never>?
    private var fetchAfterAdoptionAgain = false
    private var sendAfterBatchAgain = false
    /// O tamanho do lote agora (`CloudKitMapping.nextBatchLimit`): cai à metade a cada recusa por tamanho (`limitExceeded`), até 1,
    /// como o CloudKit pede (sem isso o motor reenviaria o mesmo lote grande sem fim), e dobra, até o máximo, a cada envio aceito.
    private var batchLimit = CloudKitSyncEngine.maximumBatchSize

    /// - Parameters:
    ///   - container: o container do app (`iCloud.com.joaocosta.Mural`), já criado por quem confere o entitlement.
    ///   - scope: o banco deste motor; o coordenador deve ser o do mesmo banco.
    ///   - store: onde o estado do motor é guardado entre execuções (`engineState(for:)`).
    public init(container: CKContainer, scope: CloudDatabaseScope, coordinator: BoardSyncCoordinator, store: SyncMetadataStore) {
        self.container = container
        self.scope = scope
        self.coordinator = coordinator
        self.store = store
    }

    isolated deinit {
        fetchAfterAdoptionTask?.cancel()
        sendAfterBatchTask?.cancel()
    }

    // MARK: Início

    /// Cria o `CKSyncEngine` do banco com o estado guardado da última execução. Estado ilegível não impede o começo: o motor parte do
    /// zero e busca tudo de novo, o que a junção do coordenador aceita sem efeito (valores iguais não mudam nada). Chamar de novo não
    /// faz nada.
    public func start() async throws {
        let data = try await store.engineState(for: scope)
        guard syncEngine == nil else { return }

        // Dados vazios são o estado apagado numa troca de conta (o `SyncMetadataStore` não tem como remover o arquivo).
        var serialization: CKSyncEngine.State.Serialization?
        if let data, !data.isEmpty {
            do {
                serialization = try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
            } catch {
                Logger.sync.error("Estado do motor ilegível no banco \(self.scope.rawValue, privacy: .public); recomeçando do zero")
            }
        }
        let database = scope == .private ? container.privateCloudDatabase : container.sharedCloudDatabase
        syncEngine = CKSyncEngine(CKSyncEngine.Configuration(database: database, stateSerialization: serialization, delegate: self))
        await adoptExistingZones(in: database)
    }

    /// Varredura de todas as zonas do banco, uma vez por execução: adota o mural cuja zona este Mac ainda não acompanha. Cobre o que
    /// a adoção dentro do evento não vê — zona que já existia antes desta versão (o motor já tinha passado dela e descartado os
    /// registros), convite aceito em outro Mac, adoção que falhou. A busca completa delas fica para `fetchNow()`, que o app chama
    /// depois de ligar os motores. Sem rede, nada muda: a próxima execução tenta de novo.
    private func adoptExistingZones(in database: CKDatabase) async {
        do {
            let zones = try await database.allRecordZones()
            _ = await adopt(zones.map { CloudZoneID($0.zoneID) })
        } catch {
            Logger.sync.error(
                "Varredura das zonas do banco \(self.scope.rawValue, privacy: .public) falhou: \(String(describing: error), privacy: .private)"
            )
        }
    }

    /// Adota as zonas de mural que este Mac não acompanha (`BoardSyncCoordinator.adoptZone`), com a permissão de partida de
    /// `CloudKitMapping.adoptionInfo`. Zona recusada, já acompanhada ou que não é de mural fica como está.
    /// - Returns: se alguma zona foi adotada (e precisa da busca completa).
    private func adopt(_ zones: [CloudZoneID]) async -> Bool {
        var adoptedAny = false
        for zone in zones {
            guard let cloud = CloudKitMapping.adoptionInfo(for: zone, scope: scope) else { continue }
            do {
                if try await coordinator.adoptZone(zone, cloud: cloud, name: nil) == .adopted {
                    adoptedAny = true
                    Logger.sync.notice("Zona adotada: \(zone.name, privacy: .public) no banco \(self.scope.rawValue, privacy: .public)")
                }
            } catch {
                Logger.sync.error("Zona \(zone.name, privacy: .public) não adotada: \(String(describing: error), privacy: .private)")
            }
        }
        return adoptedAny
    }

    /// A busca completa das zonas adotadas durante um evento, pedida depois dele. A Apple pede que `handleEvent` não chame
    /// `fetchChanges`: a tarefa não é aguardada, e a espera curta a deixa começar depois que o evento termina.
    private func scheduleFetchAfterAdoption() {
        fetchAfterAdoptionAgain = true
        guard fetchAfterAdoptionTask == nil else { return }
        fetchAfterAdoptionTask = Task { [weak self] in await self?.runScheduledFetch() }
    }

    private func runScheduledFetch() async {
        repeat {
            fetchAfterAdoptionAgain = false
            do {
                try await Task.sleep(for: .milliseconds(200))
            } catch {
                break
            }
            guard !Task.isCancelled else { break }
            do {
                try await fetchNow()
            } catch {
                Logger.sync.error("Busca depois da adoção falhou: \(String(describing: error), privacy: .private)")
            }
        } while fetchAfterAdoptionAgain && !Task.isCancelled
        if !Task.isCancelled { fetchAfterAdoptionTask = nil }
    }

    /// Pede um envio novo fora de `handleEvent`, como a Apple pede: pela documentação, `sendChanges(_:)` só volta depois de o delegado
    /// tratar os eventos do envio, então chamá-lo de dentro do evento esperaria pelo próprio evento.
    private func scheduleSendAfterBatch() {
        sendAfterBatchAgain = true
        guard sendAfterBatchTask == nil else { return }
        sendAfterBatchTask = Task { [weak self] in await self?.runScheduledSend() }
    }

    private func runScheduledSend() async {
        repeat {
            sendAfterBatchAgain = false
            do {
                try await sendNow()
            } catch {
                if !Task.isCancelled {
                    Logger.sync.error("Envio depois do lote falhou: \(String(describing: error), privacy: .private)")
                }
            }
        } while sendAfterBatchAgain && !Task.isCancelled
        if !Task.isCancelled { sendAfterBatchTask = nil }
    }

    // MARK: Entrada pública

    /// Liga quem recebe os convites (`CKShare`) que uma busca ou uma busca completa traz. O convite não é parte do mural, então não
    /// passa pelo coordenador: vai direto a quem mostra o compartilhamento. O handler roda no actor deste motor e deve voltar logo.
    public func setShareHandler(_ handler: @escaping @Sendable ([ShareSummary]) -> Void) {
        shareHandler = handler
    }

    /// Acrescenta pendências, como o app faz com o que `BoardSyncCoordinator.pendingChanges(for:)` devolve depois de gravar o mural.
    /// O motor agenda o envio sozinho.
    /// - Throws: `CloudKitSyncEngineError.notStarted` antes de `start()`.
    public func add(_ changes: Set<PendingChange>) throws {
        let engine = try requireEngine()
        saveBuilds.noteQueued(changes)
        let new = changes.subtracting(Self.queued(in: engine))
        guard !new.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: new.map(\.engineChange))
    }

    /// Cria no iCloud a zona do mural. Só o dono, no banco privado: o convidado recebe a zona do dono.
    /// - Returns: a zona como o dono a vê.
    /// - Throws: `CloudKitSyncEngineError.notStarted` ou `.notOwner` (banco compartilhado).
    @discardableResult
    public func startZone(for boardID: BoardID) throws -> CloudZoneID {
        let engine = try requireEngine()
        guard scope == .private else { throw CloudKitSyncEngineError.notOwner }
        let zone = CloudZoneID(name: CloudSchema.zoneName(for: boardID))
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zone.ckZoneID))])
        return zone
    }

    /// Apaga do iCloud a zona do mural, com tudo o que há nela, e esquece o que o motor tinha para enviar a ela. Só o dono, no banco
    /// privado. Quem chama faz antes `BoardSyncCoordinator.stopTracking`: assim, quando a busca trouxer a zona apagada, o coordenador
    /// a ignora e o mural continua neste Mac, só local (nos outros Macs ele sai).
    /// - Throws: `CloudKitSyncEngineError.notStarted` ou `.notOwner` (banco compartilhado).
    public func deleteZone(for boardID: BoardID) throws {
        let engine = try requireEngine()
        guard scope == .private else { throw CloudKitSyncEngineError.notOwner }
        let zone = CloudZoneID(name: CloudSchema.zoneName(for: boardID))
        replacePending(in: [zone], with: [], engine: engine)
        engine.state.add(pendingDatabaseChanges: [.deleteZone(zone.ckZoneID)])
    }

    /// O convidado deixa o mural: apagar o convite da zona inteira (o `CKShare`) pelo banco compartilhado tira esta pessoa do convite,
    /// e a zona some para ela sem afetar o dono nem os outros convidados. O apagamento fica na fila do motor, que o repete sem rede, e
    /// a troca de pendências (`replacePending`) nunca o tira dali. Esquece o que o motor tinha para enviar à zona: sem acesso, nada
    /// mais pode ser enviado. Quem chama faz antes `BoardSyncCoordinator.declineZone(of:)` e `stopTracking`, como com `deleteZone`:
    /// enquanto o servidor não confirma, a busca que ainda mostrar a zona não a adota de novo.
    /// - Throws: `CloudKitSyncEngineError.notStarted` ou `.notGuest` (banco privado).
    public func leaveZone(_ zone: CloudZoneID) throws {
        let engine = try requireEngine()
        guard scope == .shared else { throw CloudKitSyncEngineError.notGuest }
        replacePending(in: [zone], with: [], engine: engine)
        let leaving = PendingChange.delete(CloudKitMapping.zoneShareRecordID(in: zone))
        guard !engine.state.pendingRecordZoneChanges.contains(leaving.engineChange) else { return }
        engine.state.add(pendingRecordZoneChanges: [leaving.engineChange])
    }

    /// Envia agora o que está pendente, sem esperar a agenda do motor. Fora de `handleEvent`, como a Apple pede.
    public func sendNow() async throws {
        try await requireEngine().sendChanges()
    }

    /// Busca agora o que mudou no iCloud, sem esperar a agenda do motor. Antes, busca inteira cada zona marcada para busca completa
    /// (`BoardSyncCoordinator.zonesNeedingFullFetch`: o app não conseguiu gravar o que chegou, e o motor já passou daquelas
    /// mudanças). Fora de `handleEvent`, como a Apple pede.
    public func fetchNow() async throws {
        let engine = try requireEngine()
        await fullFetchMarkedZones(engine: engine)
        try await engine.fetchChanges()
    }

    // MARK: CKSyncEngineDelegate

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            await saveEngineState(update.stateSerialization)
        case .accountChange(let change):
            await handleAccountChange(change.changeType)
        case .fetchedDatabaseChanges(let changes):
            await handleZoneDeletions(changes.deletions, engine: syncEngine)
            // Zona nova (convite aceito, mural do dono vindo de outro Mac dele): adotada aqui, antes de o motor buscar os registros
            // dela. A busca completa garante o que o motor já tenha deixado passar.
            if await adopt(changes.modifications.map { CloudZoneID($0.zoneID) }) { scheduleFetchAfterAdoption() }
        case .fetchedRecordZoneChanges(let changes):
            await handleFetched(changes, engine: syncEngine)
        case .sentRecordZoneChanges(let sent):
            await handleSent(sent, engine: syncEngine)
        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                Logger.sync.error(
                    "Zona não criada: \(failure.zone.zoneID.zoneName, privacy: .public) (código \(failure.error.code.rawValue))")
            }
            for (zone, error) in sent.failedZoneDeletes {
                Logger.sync.error("Zona não apagada: \(zone.zoneName, privacy: .public) (código \(error.code.rawValue))")
            }
            note("sentDatabaseChanges")
        case .willFetchChanges: note("willFetchChanges")
        case .willFetchRecordZoneChanges(let fetch): note("willFetchRecordZoneChanges", zone: fetch.zoneID)
        case .didFetchRecordZoneChanges(let fetch):
            if let error = fetch.error {
                Logger.sync.error("Busca da zona \(fetch.zoneID.zoneName, privacy: .public) com erro (código \(error.code.rawValue))")
            } else {
                note("didFetchRecordZoneChanges", zone: fetch.zoneID)
            }
        case .didFetchChanges: note("didFetchChanges")
        case .willSendChanges: note("willSendChanges")
        case .didSendChanges:
            deferredSaves.removeAll()
            if needsSendAfterBatch {
                needsSendAfterBatch = false
                scheduleSendAfterBatch()
            }
            note("didSendChanges")
        @unknown default: note("evento desconhecido")
        }
    }

    /// As opções da próxima busca: as do motor, sem as zonas recusadas por este Mac (excluídas, abandonadas ou tiradas do iCloud),
    /// até o servidor confirmar o apagamento delas. Sem isso, a próxima mudança numa zona abandonada a traria de volta.
    public func nextFetchChangesOptions(
        _ context: CKSyncEngine.FetchChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.FetchChangesOptions {
        var options = context.options
        let declined = (try? await coordinator.declinedZones()) ?? []
        guard !declined.isEmpty else { return options }
        options.scope = CloudKitMapping.fetchScope(options.scope, excluding: Set(declined.map(\.ckZoneID)))
        return options
    }

    /// O lote de envio: as pendências do escopo pedido, no máximo `batchLimit`, em ordem fixa. Cada registro é pedido ao
    /// coordenador e convertido; o que ele não monta de vez (`nil`, cartão grande demais, registro inválido) sai da fila do motor e
    /// fica de fora, e o que falhou por um erro que pode passar fica na fila, adiado até o próximo envio. Os que ficam de fora não
    /// contam no máximo (`CloudKitMapping.nextBatch`). A diferença com a base é a fila de verdade, então o que sai daqui volta
    /// quando o app chamar `add(_:)` de novo.
    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let requested = context.options.scope
        let deferred = deferredSaves
        let ordered = syncEngine.state.pendingRecordZoneChanges
            .filter { requested.contains($0) && !Self.isDeferred($0, in: deferred) }
            .sorted(by: Self.isOrdered)
        let chosen = await CloudKitMapping.nextBatch(from: ordered, limit: batchLimit) { recordID in
            await self.record(for: recordID, engine: syncEngine)
        }
        guard !chosen.changes.isEmpty else { return nil }
        let records = chosen.records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: chosen.changes) { records[$0] }
    }

    // MARK: Eventos

    private func saveEngineState(_ serialization: CKSyncEngine.State.Serialization) async {
        do {
            try await store.saveEngineState(try JSONEncoder().encode(serialization), for: scope)
        } catch {
            Logger.sync.error(
                "Estado do motor não gravado no banco \(self.scope.rawValue, privacy: .public): \(String(describing: error), privacy: .private)"
            )
        }
    }

    /// `signOut` e `switchAccounts`: o que há aqui pertence a outra conta. Todos os murais deste banco saem com `.accountChanged` e o
    /// estado do motor é apagado (o motor já zera a fila). `signIn` só busca, o que o motor faz sozinho.
    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange.ChangeType) async {
        switch change {
        case .signIn:
            note("accountChange (entrou)")
        case .signOut, .switchAccounts:
            note("accountChange (saiu ou trocou)")
            await forgetEverything()
        @unknown default:
            note("accountChange desconhecido")
        }
    }

    private func forgetEverything() async {
        fetchAfterAdoptionTask?.cancel()
        fetchAfterAdoptionTask = nil
        fetchAfterAdoptionAgain = false
        sendAfterBatchTask?.cancel()
        sendAfterBatchTask = nil
        sendAfterBatchAgain = false
        let boardIDs: [BoardID]
        do {
            boardIDs = try await store.boardIDs()
        } catch {
            Logger.sync.error("Murais não listados na troca de conta: \(String(describing: error), privacy: .private)")
            boardIDs = []
        }
        // O coordenador ignora o mural de outro banco, e um estado ilegível não impede os outros de saírem.
        for id in boardIDs {
            let zone = CloudZoneID(name: CloudSchema.zoneName(for: id))
            do {
                try await coordinator.handleZoneDeleted(zone, reason: .accountChanged)
            } catch {
                Logger.sync.error("Mural \(zone.name, privacy: .public) não removido: \(String(describing: error), privacy: .private)")
            }
        }
        do {
            try await store.saveEngineState(Data(), for: scope)
        } catch {
            Logger.sync.error("Estado do motor não apagado: \(String(describing: error), privacy: .private)")
        }
        do {
            try await store.saveDeclinedZones([], for: scope)
        } catch {
            Logger.sync.error("Zonas recusadas não apagadas: \(String(describing: error), privacy: .private)")
        }
    }

    /// Zona apagada: no banco compartilhado, sempre acesso perdido; no privado, pelo motivo do CloudKit (`CloudKitMapping`). A fila
    /// do motor para a zona é esvaziada: ela já não existe.
    private func handleZoneDeletions(_ deletions: [CKDatabase.DatabaseChange.Deletion], engine: CKSyncEngine) async {
        for deletion in deletions {
            let zone = CloudZoneID(deletion.zoneID)
            let reason = CloudKitMapping.removalReason(for: deletion.reason, in: scope)
            Logger.sync.notice("Zona apagada: \(zone.name, privacy: .public) (\(String(describing: reason), privacy: .public))")
            // A zona já não existe, nem o convite que o convidado ia apagar para sair dela.
            replacePending(in: [zone], with: [], settled: [CloudKitMapping.zoneShareRecordID(in: zone)], engine: engine)
            do {
                try await coordinator.handleZoneDeleted(zone, reason: reason)
            } catch {
                Logger.sync.error("Zona \(zone.name, privacy: .public) não tratada: \(String(describing: error), privacy: .private)")
            }
        }
    }

    private func handleFetched(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges, engine: CKSyncEngine) async {
        let outcome = CloudKitMapping.fetchOutcome(
            modifications: changes.modifications.map(\.record),
            deletions: changes.deletions.map { (recordID: $0.recordID, recordType: $0.recordType) })
        if !outcome.saved.isEmpty || !outcome.deleted.isEmpty {
            do {
                let before = Self.queued(in: engine)
                let waiting = saveBuilds.beginWaiting(on: before)
                defer { saveBuilds.endWaiting(waiting) }
                let remaining = try await coordinator.handleFetched(saved: outcome.saved, deleted: outcome.deleted)
                replacePending(in: outcome.zones, with: remaining, before: saveBuilds.unrequeued(before), engine: engine)
            } catch {
                Logger.sync.error("Busca não tratada: \(String(describing: error), privacy: .private)")
                await keepPendingOfBoards(in: outcome.zones, engine: engine)
            }
        }
        deliver(outcome.shares)
    }

    /// Entrega os convites de uma busca a quem os recebe, depois de o coordenador tratar os registros da mesma leva.
    private func deliver(_ shares: [ShareSummary]) {
        guard !shares.isEmpty else { return }
        shareHandler?(shares)
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) async {
        let outcome = CloudKitMapping.sendOutcome(
            savedRecords: sent.savedRecords,
            failedSaves: sent.failedRecordSaves.map { ($0.record, $0.error) },
            deletedRecordIDs: sent.deletedRecordIDs,
            failedDeletes: sent.failedRecordDeletes)
        batchLimit = CloudKitMapping.nextBatchLimit(after: outcome, current: batchLimit, maximum: Self.maximumBatchSize)
        do {
            let before = Self.queued(in: engine)
            let waiting = saveBuilds.beginWaiting(on: before)
            defer { saveBuilds.endWaiting(waiting) }
            let remaining = try await coordinator.handleSent(saved: outcome.saved, deleted: outcome.deleted, failures: outcome.failures)
            let refused = outcome.refused
            // O servidor aceitou o apagamento do convite (a saída do mural): ele não fica na fila, mesmo que o motor ainda o tenha.
            replacePending(
                in: outcome.zones, with: remaining.filter { !refused.contains($0.recordID) }, settled: Set(outcome.deleted),
                before: saveBuilds.unrequeued(before), engine: engine)
            // Falha passageira: o motor tenta de novo; se ele a tirou da fila, ela volta.
            keepPending(outcome.retriedByEngine, engine: engine)
        } catch {
            Logger.sync.error("Envio não tratado: \(String(describing: error), privacy: .private)")
            keepPending(outcome.retriedByEngine, engine: engine)
            await keepPendingOfBoards(in: outcome.zones, engine: engine)
        }
    }

    // MARK: Busca completa

    private func fullFetchMarkedZones(engine: CKSyncEngine) async {
        let zones: [CloudZoneID]
        do {
            zones = try await coordinator.zonesNeedingFullFetch()
        } catch {
            Logger.sync.error("Zonas para busca completa não listadas: \(String(describing: error), privacy: .private)")
            return
        }
        for zone in zones {
            for attempt in 0...Self.fullFetchRetries {
                // Uma pausa curta deixa terminar a leva do motor que acabou de invalidar o instantâneo.
                guard !Task.isCancelled else { return }
                if attempt > 0 {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
                guard await fullFetch(zone, attempt: attempt, engine: engine) else { break }
            }
        }
    }

    /// Quantas vezes a busca completa de uma zona é repetida quando o instantâneo é descartado por um evento que chegou durante a
    /// leitura. Na adoção isso é o normal: o motor busca as mudanças da zona nova ao mesmo tempo.
    private static let fullFetchRetries = 3

    /// Uma busca completa da zona.
    /// - Returns: se o instantâneo foi descartado (o estado mudou durante a leitura) e vale repetir.
    private func fullFetch(_ zone: CloudZoneID, attempt: Int, engine: CKSyncEngine) async -> Bool {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(Self.fullFetchScratchPrefix)\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        do {
            // A marca vem antes da rede: um evento que chegue enquanto a zona é lida invalida este instantâneo.
            let stamp = await coordinator.fullFetchStamp(for: zone)
            let fetched = try await Self.allRecords(in: zone.ckZoneID, database: engine.database, copyingAssetsTo: scratch)
            let before = Self.queued(in: engine)
            let waiting = saveBuilds.beginWaiting(on: before)
            defer { saveBuilds.endWaiting(waiting) }
            let remaining = try await coordinator.handleFullFetch(zone, records: fetched.records, stamp: stamp)
            replacePending(in: [zone], with: remaining, before: saveBuilds.unrequeued(before), engine: engine)
            deliver(fetched.shares)
        } catch BoardSyncCoordinatorError.staleFullFetch {
            // As marcas continuam; depois da última repetição, a próxima chamada de `fetchNow()` tenta de novo.
            Logger.sync.notice(
                "Busca completa da zona \(zone.name, privacy: .public) descartada (tentativa \(attempt + 1) de \(Self.fullFetchRetries + 1)): o estado mudou durante a leitura"
            )
            return true
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            replacePending(in: [zone], with: [], settled: [CloudKitMapping.zoneShareRecordID(in: zone)], engine: engine)
            do {
                let reason = CloudKitMapping.removalReason(forMissingZone: error.code, in: scope)
                try await coordinator.handleZoneDeleted(zone, reason: reason)
            } catch {
                Logger.sync.error("Zona \(zone.name, privacy: .public) não tratada: \(String(describing: error), privacy: .private)")
            }
        } catch {
            // A marca continua: a próxima chamada de `fetchNow()` tenta de novo.
            Logger.sync.error(
                "Busca completa da zona \(zone.name, privacy: .public) falhou: \(String(describing: error), privacy: .private)")
        }
        return false
    }

    /// Todos os registros que a zona tem agora: as mudanças desde o começo (`since: nil`), página a página. Um registro que falha ou
    /// não converte interrompe tudo (lança), porque na busca completa o que não vem conta como apagado. Os arquivos (`CKAsset`) são
    /// copiados para `directory` na hora: o arquivo do CloudKit pode sumir quando a operação termina.
    ///
    /// O convite da zona vem junto dos registros e é separado antes de converter (`CloudKitMapping.separatingShares`): como registro
    /// do mural ele não converteria, e a busca completa nunca terminaria.
    @concurrent
    private nonisolated static func allRecords(
        in zoneID: CKRecordZone.ID, database: CKDatabase, copyingAssetsTo directory: URL
    ) async throws -> (records: [CloudRecord], shares: [ShareSummary]) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var records: [CloudRecord] = []
        var shares: [ShareSummary] = []
        var token: CKServerChangeToken?
        var moreComing = true
        while moreComing {
            let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            let (muralRecords, pageShares) = CloudKitMapping.separatingShares(
                from: try page.modificationResultsByID.values.map { try $0.get().record })
            shares.append(contentsOf: pageShares)
            for ckRecord in muralRecords {
                var record = try CloudRecord(ckRecord)
                for (key, value) in record.fields {
                    guard case .asset(let source) = value else { continue }
                    let copy = directory.appendingPathComponent(UUID().uuidString, isDirectory: false)
                    try FileManager.default.copyItem(at: source, to: copy)
                    record.fields[key] = .asset(copy)
                }
                records.append(record)
            }
            CloudKitMapping.applyFullFetchDeletions(
                page.deletions.map { (id: CloudRecordID($0.recordID), recordType: $0.recordType) },
                records: &records, shares: &shares)
            token = page.changeToken
            moreComing = page.moreComing
        }
        return (records, shares)
    }

    // MARK: Interno

    private func requireEngine() throws -> CKSyncEngine {
        guard let syncEngine else { throw CloudKitSyncEngineError.notStarted }
        return syncEngine
    }

    private func note(_ name: String, zone: CKRecordZone.ID? = nil) {
        if let zone {
            Logger.sync.debug(
                "Evento \(name, privacy: .public) (\(zone.zoneName, privacy: .public)) no banco \(self.scope.rawValue, privacy: .public)")
        } else {
            Logger.sync.debug("Evento \(name, privacy: .public) no banco \(self.scope.rawValue, privacy: .public)")
        }
    }

    /// Troca as pendências do motor nas `zones` pelas que o coordenador devolveu: tira as que não voltaram e põe as novas. Só mexe no
    /// que mudou, para não reiniciar o que o motor já tem agendado. O apagamento do convite da zona inteira (a saída do convidado) só
    /// sai se estiver em `settled`, e quem esperou o coordenador passa em `before` a fila de antes da espera: veja
    /// `CloudKitMapping.pendingReplacement`. O que o coordenador devolveu também conta como reposto para a montagem em curso
    /// (`saveBuilds`): ele pode ter lido o mural depois de quem está montando.
    private func replacePending(
        in zones: Set<CloudZoneID>, with changes: Set<PendingChange>, settled: Set<CloudRecordID> = [],
        before: Set<PendingChange>? = nil, engine: CKSyncEngine
    ) {
        saveBuilds.noteQueued(changes)
        let current = Self.queued(in: engine)
        let replacement = CloudKitMapping.pendingReplacement(current: current, before: before, in: zones, with: changes, settled: settled)
        if !replacement.stale.isEmpty { engine.state.remove(pendingRecordZoneChanges: replacement.stale.map(\.engineChange)) }
        if !replacement.new.isEmpty { engine.state.add(pendingRecordZoneChanges: replacement.new.map(\.engineChange)) }
    }

    /// Garante que as pendências estão na fila do motor, sem repetir as que já estão, e as conta como repostas (`saveBuilds`).
    private func keepPending(_ changes: Set<PendingChange>, engine: CKSyncEngine) {
        saveBuilds.noteQueued(changes)
        let missing = changes.subtracting(Self.queued(in: engine))
        if !missing.isEmpty { engine.state.add(pendingRecordZoneChanges: missing.map(\.engineChange)) }
    }

    /// O coordenador tratou os murais bons da leva e relançou o erro do que falhou: o que os bons têm pendente volta à fila, só
    /// acrescentado, porque o motor já tirou da fila o que enviou. O mural que falhou não é reposto (reenviaria o mesmo conflito
    /// em laço): fica como está até a próxima gravação ou abertura.
    private func keepPendingOfBoards(in zones: Set<CloudZoneID>, engine: CKSyncEngine) async {
        let failed = await coordinator.failedInLastBatch
        for zone in zones {
            guard let id = CloudSchema.boardID(fromZoneName: zone.name), !failed.contains(id) else { continue }
            do {
                keepPending(try await coordinator.pendingChanges(for: id), engine: engine)
            } catch {
                Logger.sync.error(
                    "Pendências do mural \(zone.name, privacy: .public) não repostas: \(String(describing: error), privacy: .private)")
            }
        }
    }

    /// As pendências que estão agora na fila do motor.
    private static func queued(in engine: CKSyncEngine) -> Set<PendingChange> {
        Set(engine.state.pendingRecordZoneChanges.compactMap { PendingChange($0) })
    }

    /// O registro de uma pendência de gravação. Quando o coordenador não o monta de vez, a pendência sai da fila do motor e o lote o
    /// ignora; quando o erro pode passar (ler o banco ou o mural), ela fica na fila e só sai deste envio (`deferredSaves`). A gravação
    /// que a pessoa fez enquanto o coordenador montava o registro também fica: ele pode ter lido o mural antes dela.
    private func record(for recordID: CKRecord.ID, engine: CKSyncEngine) async -> CKRecord? {
        let id = CloudRecordID(recordID)
        saveBuilds.begin(id)
        defer { saveBuilds.end(id) }
        do {
            if let record = try await coordinator.record(for: id) { return try CloudKitMapping.recordToSend(record) }
        } catch {
            // `recordTooLarge` já virou aviso do mural no coordenador.
            Logger.sync.error(
                "Registro não montado: \(recordID.recordName, privacy: .public) (\(String(describing: error), privacy: .private))")
            guard CloudKitMapping.dropsPendingSave(after: error) else {
                deferredSaves.insert(recordID)
                return nil
            }
        }
        if saveBuilds.wasRequeued(id) {
            needsSendAfterBatch = true
        } else {
            engine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
        }
        return nil
    }

    private static func isDeferred(_ change: CKSyncEngine.PendingRecordZoneChange, in deferred: Set<CKRecord.ID>) -> Bool {
        if case .saveRecord(let id) = change { deferred.contains(id) } else { false }
    }

    /// Ordem fixa: por zona, gravações antes de apagamentos e depois pelo nome do registro, como no `InMemorySyncEngine`.
    private static func isOrdered(_ lhs: CKSyncEngine.PendingRecordZoneChange, _ rhs: CKSyncEngine.PendingRecordZoneChange) -> Bool {
        key(of: lhs).lexicographicallyPrecedes(key(of: rhs))
    }

    private static func key(of change: CKSyncEngine.PendingRecordZoneChange) -> [String] {
        switch change {
        case .saveRecord(let id): [id.zoneID.ownerName, id.zoneID.zoneName, "0", id.recordName]
        case .deleteRecord(let id): [id.zoneID.ownerName, id.zoneID.zoneName, "1", id.recordName]
        @unknown default: ["", "", "2", ""]
        }
    }
}
#endif
