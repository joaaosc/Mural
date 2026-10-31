import CloudKit
import Foundation
import MuralKit
import MuralSync
import Observation
import os

/// De onde vem o iCloud desta execução do app.
enum CloudSyncMode: Equatable, Sendable {
    /// Sem sincronização: nenhum motor, nenhum `CKContainer`.
    case off
    /// O iCloud falso, em memória, dos testes (`-uiTesting`).
    case inMemory
    /// O iCloud de verdade. Só com o entitlement de CloudKit.
    case cloudKit
}

/// Um aviso para a pessoa sobre um mural que mudou por causa do iCloud, ou sobre um convite que não deu certo. Texto simples por
/// ora; a Fase 3 refina.
struct CloudSyncNotice: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// O mural do aviso; `nil` quando o aviso não é de um mural que este Mac tenha (um convite que não vale, por exemplo).
    var boardID: BoardID?
    var message: String
    /// O título do alerta. O padrão é o de um mural que saiu do iCloud.
    var title = "Mural fora do iCloud"
    /// O endereço do convite cujo acesso a pessoa pode pedir ao dono (`CloudSyncController.requestAccess(to:)`); `nil` nos demais
    /// avisos. A interface mostra o botão de pedir acesso quando há um.
    var requestAccessURL: URL?
}

/// O controlador da sincronização no app: monta, para cada banco do iCloud (privado e compartilhado), o coordenador e o motor, liga
/// o coordenador às sessões de janela (`CloudSyncBridge`) e guarda o que a interface mostra (`issues`, `notices`).
///
/// Não decide nada sobre o conteúdo: o que enviar, como juntar e o que apagar são do coordenador. Aqui só se ligam as peças e se
/// dizem ao motor os momentos de buscar e enviar.
@MainActor
@Observable
final class CloudSyncController {
    /// O container do app no iCloud. Sem isolamento: a pasta do iCloud Drive o lê fora do Main Actor.
    nonisolated static let containerIdentifier = "iCloud.com.joaocosta.Mural"

    /// O nome do usuário no iCloud falso dos testes.
    nonisolated static let testUser = "ui-test"

    /// O nome do convidado de teste no iCloud falso (`inviteTestGuest(to:)`).
    nonisolated static let testGuest = "convidado-teste"

    private static let log = Logger(subsystem: "com.joaocosta.Mural", category: "Sincronização")
    /// Quantos avisos a lista guarda; ao passar, o mais antigo sai.
    private static let maxNotices = 20
    private static let scopes: [CloudDatabaseScope] = [.private, .shared]

    private struct Channel {
        var coordinator: BoardSyncCoordinator
        var engine: any CloudSyncEngine
    }

    /// O modo em uso. Pedir `.cloudKit` sem o entitlement dá `.off`: criar o container sem ele encerra o app.
    let mode: CloudSyncMode

    /// O que impede cada mural de sincronizar por inteiro, como os coordenadores o dizem depois do último evento que o controlador
    /// provocou (`start`, `fetch`, `send`, `track`). Mural sem aviso não aparece.
    private(set) var issues: [BoardID: SyncIssue] = [:]

    /// Os avisos de murais que saíram do iCloud, do mais antigo ao mais novo, até a pessoa dispensá-los.
    private(set) var notices: [CloudSyncNotice] = []

    /// O convite de cada mural como a última busca que o trouxe o mandou: quem foi convidado, a permissão e o endereço. Convite
    /// apagado (o dono parou de compartilhar) ou mural que saiu do iCloud neste Mac sai daqui. A interface de compartilhamento o usa.
    private(set) var shareStates: [BoardID: ShareSummary] = [:]

    /// Há conta do iCloud neste Mac; sem ela a interface explica por que não dá para compartilhar. Com o iCloud falso é sempre `true`.
    /// Com o de verdade vem de `CKContainer.accountStatus()` ao ligar e a cada `CKAccountChanged`, e só `.available` conta. Começa
    /// `true` até a primeira resposta (e não muda se a leitura falha): um "entre no iCloud" errado seria pior que o silêncio.
    private(set) var accountAvailable = true

    /// Os murais que o controlador está enviando agora (`sendPending`): entram quando o envio começa e saem quando ele volta, com os
    /// avisos já relidos. A interface mostra "Enviando ao iCloud…" enquanto o mural está aqui.
    private(set) var sendingBoards = Set<BoardID>()

    /// O controlador do app, para quem não tem como recebê-lo pelo construtor (o delegado do app). `nil` com a sincronização
    /// desligada; só `MuralApp` o define.
    static var current: CloudSyncController?

    /// Quanto se espera, depois da última gravação de um mural, para enviar: gravações em sequência (digitação) viram um envio só.
    static let defaultSendDelay: Duration = .seconds(1)

    /// A espera de envio de um mural em Live Share com outra pessoa (`liveBoards`): menor que a de uso, para as mudanças chegarem
    /// antes aos outros.
    static let liveSendDelay: Duration = .milliseconds(300)

    private let registry: BoardSessionRegistry
    private let delivery: BoardDelivery
    private let openSessions: OpenBoardSessions
    private let sendDelay: Duration
    @ObservationIgnored private var channels: [CloudDatabaseScope: Channel] = [:]
    /// O início, em andamento ou já feito: quem chama `start()` de novo espera esta mesma tarefa, e o que depende do início
    /// (`fetch`, `send`, `track`, `putInCloud`) também. `nil` até alguém ligar o controlador.
    @ObservationIgnored private var startTask: Task<Void, Never>?
    /// O fim da fila dos convites: cada leva espera a anterior, para duas não trocarem o `cloud` do mesmo mural ao mesmo tempo.
    @ObservationIgnored private var shareChain: Task<Void, Never>?
    /// O envio agendado de cada mural; uma nova gravação o cancela e agenda outro (a espera recomeça).
    /// O laço que acompanha a troca de conta do iCloud; vive enquanto o controlador vive.
    @ObservationIgnored private var accountTask: Task<Void, Never>?
    @ObservationIgnored private var sendTasks: [BoardID: Task<Void, Never>] = [:]
    /// Quantos `sendPending` de cada mural estão em andamento: um envio lento pode ainda estar rodando quando o seguinte começa, e o
    /// mural só sai de `sendingBoards` quando o último volta.
    @ObservationIgnored private var sendsInFlight: [BoardID: Int] = [:]
    /// O iCloud falso e o usuário deste Mac nele; só com `.inMemory`. O convite de teste (`inviteTestGuest(to:)`) mexe nele direto.
    @ObservationIgnored private let fakeCloud: (cloud: InMemoryCloud, user: String)?
    /// Os murais que esperam a primeira busca, como o último `refreshIssues` os leu dos coordenadores. A sessão que se abre depois
    /// recebe daqui.
    @ObservationIgnored private var awaitingFirstFetch = Set<BoardID>()
    /// A releitura agendada pelo aviso da ponte (`scheduleRefresh`), enquanto ela existe, e se chegou outro aviso durante ela.
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAgain = false
    /// Quem avisa da interface de compartilhamento do sistema; só existe no modo `.cloudKit`.
    @ObservationIgnored private var sharingObserver: CKSystemSharingUIObserver?
    /// O container do iCloud de verdade; `nil` fora do modo `.cloudKit`. O aceite de convites o usa.
    @ObservationIgnored private var cloudContainer: CKContainer?
    /// O convite de pessoas pelo iCloud (`CKShare`); só existe no modo `.cloudKit`. A interface o usa para montar o botão Convidar.
    @ObservationIgnored private(set) var shareService: ShareService?
    /// Os murais em Live Share com outra pessoa conferida; quem define é o controlador do Live Share. O envio deles espera só
    /// `liveSendDelay` (se for menor que a espera comum).
    @ObservationIgnored var liveBoards: Set<BoardID> = []
    /// Chamado com o mural depois de um envio dele que levou mudanças ao iCloud e voltou sem erro (`sendPending`, com os avisos já
    /// relidos): o Live Share avisa as outras pessoas para buscarem já. Um ouvinte só.
    @ObservationIgnored var onBoardSent: (@MainActor (BoardID) -> Void)?
    /// Chamado com o mural que saiu do iCloud neste Mac: o aviso de um mural removido (`post`, quando traz o mural) ou a saída da
    /// própria pessoa (`didLeave`). O Live Share sai da sessão desse mural. Um ouvinte só.
    @ObservationIgnored var onBoardLeftCloud: (@MainActor (BoardID) -> Void)?
    /// Chamado com o mural a cada gravação local dele (nunca a junção do que veio do iCloud): as cópias do iCloud Drive regravam o
    /// mural. Um ouvinte só.
    @ObservationIgnored var onLocalSave: (@MainActor (BoardID) -> Void)?
    /// A busca pedida por `requestFetch()`, enquanto ela existe, e se chegou outro pedido durante ela.
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var fetchAgain = false
    /// O `userRecordName` da pessoa deste Mac no iCloud de verdade, guardado depois da primeira leitura que deu certo
    /// (`currentUserRecordName()`). Uma troca de conta (`CKAccountChanged`) o esquece.
    @ObservationIgnored private var cachedUserRecordName: String?

    /// Há motores: a sincronização está ligada.
    var isEnabled: Bool { !channels.isEmpty }

    /// Os murais adotados do iCloud que ainda esperam o conteúdo (pacote provisório), como o último `refreshIssues` os leu.
    var boardsAwaitingFirstFetch: Set<BoardID> { awaitingFirstFetch }

    /// - Parameters:
    ///   - delivery: o roteamento das sessões de janela; a ponte junta e grava por ele, na fila serial das entregas.
    ///   - directory: onde ficam o estado de cada mural e o dos motores. O mesmo `SyncMetadataStore` serve aos dois bancos.
    ///   - cloud: o iCloud falso, que um teste divide com o "segundo Mac"; só vale com `.inMemory`.
    ///   - user: o nome do usuário no iCloud falso.
    ///   - sendDelay: a espera entre a última gravação de um mural e o envio; os testes a encurtam.
    init(
        mode: CloudSyncMode,
        registry: BoardSessionRegistry,
        delivery: BoardDelivery,
        directory: URL = LaunchConfiguration.libraryRoot().appendingPathComponent("Sync", isDirectory: true),
        cloud: InMemoryCloud = InMemoryCloud(),
        user: String = CloudSyncController.testUser,
        openSessions: OpenBoardSessions = .shared,
        sendDelay: Duration = CloudSyncController.defaultSendDelay
    ) {
        let effective: CloudSyncMode = mode == .cloudKit && !CloudAvailability.hasCloudKitEntitlement ? .off : mode
        self.mode = effective
        self.registry = registry
        self.delivery = delivery
        self.openSessions = openSessions
        self.sendDelay = sendDelay
        self.fakeCloud = effective == .inMemory ? (cloud, user) : nil
        guard effective != .off else { return }

        let store = SyncMetadataStore(directory: directory)
        let container = effective == .cloudKit ? CKContainer(identifier: Self.containerIdentifier) : nil
        for scope in Self.scopes {
            // A ponte só guarda fechos fracos para o controlador: o coordenador a segura, e o controlador segura o coordenador.
            let bridge = CloudSyncBridge(
                scope: scope, registry: registry, delivery: delivery, openSessions: openSessions,
                notify: { [weak self] notice in self?.post(notice) },
                didApplyRemote: { [weak self] in self?.scheduleRefresh() })
            let coordinator = BoardSyncCoordinator(scope: scope, store: store, host: bridge)
            let engine: any CloudSyncEngine
            if let container {
                engine = CloudKitSyncEngine(container: container, scope: scope, coordinator: coordinator, store: store)
            } else {
                engine = InMemorySyncEngine(user: user, scope: scope, cloud: cloud, coordinator: coordinator)
            }
            channels[scope] = Channel(coordinator: coordinator, engine: engine)
        }
        if let container {
            cloudContainer = container
            shareService = ShareService(container: container, library: registry.library, sync: self)
            observeSystemSharing(in: container)
            observeAccount(of: container)
        }

        // Toda sessão de janela, a que já existe e as que vierem, avisa o controlador de cada gravação local. A sessão não conhece
        // o controlador: só entrega o aviso a este fecho.
        openSessions.onRegister = { [weak self] session in self?.attach(session) }
        for session in openSessions.live { attach(session) }
    }

    isolated deinit {
        accountTask?.cancel()
    }

    // MARK: Ligar

    /// Liga os motores e entrega a cada um o que há por enviar dos murais já acompanhados (`pendingChanges(for:)`): o app pode ter
    /// sido fechado com gravações ainda não enviadas. Uma falha de um banco não impede o outro.
    ///
    /// O início é uma tarefa só: chamar de novo espera a mesma, e `fetch()`, `send()`, `track` e `putInCloud` esperam por ela antes de
    /// agir (o delegado do app busca ao ativar, às vezes antes de o início terminar). No fim, uma busca traz inteiras as zonas que a
    /// varredura dos motores adotou ao ligar (mural novo no iCloud, convite aceito em outro Mac).
    ///
    /// Com o iCloud falso (`.inMemory`), antes disso recria no iCloud falso a zona de cada mural privado acompanhado
    /// (`startZone` é idempotente). Com `-uiTestingKeep` o pacote e o estado de sincronização sobrevivem entre execuções, mas o
    /// iCloud falso nasce vazio a cada uma: sem a zona, a primeira busca a tomaria por apagada (`.zoneDeleted`), e o pacote do
    /// mural seria removido. O iCloud de verdade guarda as zonas, então não passa por aqui.
    func start() async {
        guard isEnabled else { return }
        if let startTask {
            await startTask.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performStart()
        }
        startTask = task
        await task.value
    }

    /// O corpo de `start()`. A busca do fim não espera `startTask` (seria esperar a si mesma): chama `performFetch()`.
    private func performStart() async {
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            // Antes de ligar o motor, para nenhum convite de uma busca feita logo ao começar se perder.
            await channel.engine.setShareHandler { [weak self] shares in
                Task { @MainActor [weak self] in self?.receive(shares, scope: scope) }
            }
            do {
                try await channel.engine.start()
                let ids = try await channel.coordinator.boardIDs()
                if mode == .inMemory, scope == .private {
                    for id in ids { try await channel.engine.startZone(for: id) }
                }
                for id in ids {
                    try await channel.engine.add(try await channel.coordinator.pendingChanges(for: id))
                }
            } catch {
                Self.log.error("Banco \(scope.rawValue, privacy: .public) não ligado: \(String(describing: error), privacy: .public)")
            }
        }
        await refreshIssues()
        await performFetch()
    }

    /// Passa a acompanhar o mural: o coordenador guarda o estado (`startTracking`), o dono cria a zona no iCloud (só no banco
    /// privado) e o motor recebe o que há por enviar, que é enviado já. Quem chama grava antes o `cloud` no manifesto.
    /// - Parameter sendsNow: `false` não espera o envio: o que há por enviar fica agendado, como depois de uma gravação
    ///   (`scheduleSend`), e a volta não depende da rede.
    /// - Throws: o que o coordenador ou o motor lançarem, como `BoardSyncCoordinatorError.wrongDatabase`.
    func track(_ id: BoardID, cloud: BoardCloudInfo, sendsNow: Bool = true) async throws {
        await startTask?.value
        let channel = try channel(for: cloud.database)
        if cloud.database == .private { try await channel.engine.startZone(for: id) }
        try await channel.engine.add(try await channel.coordinator.startTracking(id, cloud: cloud))
        if sendsNow {
            try await channel.engine.send()
        } else {
            scheduleSend(for: id)
        }
        await refreshIssues()
    }

    /// Põe um mural local no iCloud, do banco privado, como dono: cópia de segurança do pacote em `Backups/`, `cloud` no manifesto
    /// (pela sessão de janela, que o grava) e então `track`, que cria a zona e envia tudo.
    ///
    /// A cópia vem antes de qualquer mudança: é a rede de segurança para um primeiro envio que dê errado. Se o manifesto não
    /// grava, ou o mural não chega a ser acompanhado, o `cloud` volta a `nil`: mural com `cloud` e sem acompanhamento nunca
    /// sincronizaria, sem dizer nada.
    /// - Throws: `CloudSyncControllerError` para sincronização desligada, rascunho de exemplo ou mural que já tem `cloud`; ou o
    ///   que a biblioteca, a sessão ou o motor lançarem.
    func putInCloud(_ route: BoardRoute) async throws {
        try await moveToCloud(route, sendsNow: true)
    }

    /// Como `putInCloud`, para a janela do convite: o primeiro envio fica só agendado (a espera de `sendDelay`, como depois de uma
    /// gravação) e não é aguardado, para a janela não ficar girando num mural grande. Mural que já é do dono no iCloud não muda nada.
    /// - Throws: como `putInCloud`, mas sem `.alreadyInCloud`; `CloudSyncControllerError.notOwner` para mural de outra pessoa.
    func enableCloud(_ route: BoardRoute) async throws {
        try await moveToCloud(route, sendsNow: false)
    }

    /// O corpo de `putInCloud` (`sendsNow`) e de `enableCloud`.
    private func moveToCloud(_ route: BoardRoute, sendsNow: Bool) async throws {
        guard isEnabled else { throw CloudSyncControllerError.disabled }
        guard case .saved(let id) = route else { throw CloudSyncControllerError.notASavedBoard }
        await startTask?.value
        let library = registry.library
        guard let snapshot = try await library.open(route) else { throw BoardLibraryError.unavailableRoute(route) }
        if let current = snapshot.manifest.cloud {
            if !sendsNow, current.database == .private { return }
            throw sendsNow ? CloudSyncControllerError.alreadyInCloud : CloudSyncControllerError.notOwner
        }

        _ = try await library.backupPackage(route, to: library.rootDirectory.appendingPathComponent("Backups", isDirectory: true))
        let cloud = BoardCloudInfo(
            database: .private, zoneName: CloudSchema.zoneName(for: id), zoneOwnerName: CloudZoneID.defaultOwnerName, permission: .owner)
        do {
            try await delivery.withSession(for: route) { session, _ in try await session.setCloud(cloud) }
        } catch {
            try? await delivery.withSession(for: route) { session, _ in try await session.setCloud(nil) }
            throw error
        }
        do {
            try await track(id, cloud: cloud, sendsNow: sendsNow)
        } catch {
            // Um `send` que falha depois de o mural ser acompanhado deixa tudo certo para a próxima tentativa; só o que nem chegou a
            // ser acompanhado volta a ser local.
            let scope = CloudDatabaseScope.private
            if let ids = try? await channels[scope]?.coordinator.boardIDs(), !ids.contains(id) {
                try? await delivery.withSession(for: route) { session, _ in try await session.setCloud(nil) }
            }
            throw error
        }
    }

    // MARK: Buscar e enviar

    /// Busca agora, nos dois bancos, o que mudou no iCloud. O que chega é junto e gravado pela ponte antes de cada busca voltar. Uma
    /// falha de rede ou do iCloud fica no registro do sistema e não impede o outro banco. Espera o início (`start()`), se ele estiver
    /// em andamento.
    func fetch() async {
        await startTask?.value
        await performFetch()
    }

    /// O corpo de `fetch()`, sem esperar o início: é também a busca do fim dele. Depois dos motores, espera a fila dos convites que a
    /// busca trouxe (a permissão do mural adotado vem deles) e relê os avisos.
    private func performFetch() async {
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            do {
                try await channel.engine.fetch()
            } catch {
                Self.log.error("Busca no banco \(scope.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        await shareChain?.value
        await refreshIssues()
    }

    /// Pede uma busca (`fetch()`) sem esperar a volta: o Live Share a usa quando outra pessoa avisa que enviou. Pedidos durante uma
    /// busca em andamento viram uma só, logo depois dela, como em `scheduleRefresh()`.
    func requestFetch() {
        guard fetchTask == nil else {
            fetchAgain = true
            return
        }
        fetchTask = Task { @MainActor [weak self] in
            while let self {
                self.fetchAgain = false
                await self.fetch()
                guard self.fetchAgain else {
                    self.fetchTask = nil
                    return
                }
            }
        }
    }

    /// Envia agora, nos dois bancos, o que está pendente. Espera o início (`start()`), se ele estiver em andamento.
    func send() async {
        await startTask?.value
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            do {
                try await channel.engine.send()
            } catch {
                Self.log.error("Envio no banco \(scope.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        await refreshIssues()
    }

    // MARK: Envio depois de gravar

    /// Passa a ouvir as gravações da sessão. Só gravações locais viram envio: uma junção (`fromRemote`) nunca o faz, porque quem
    /// calcula as pendências dela é o coordenador, com o estado novo já gravado (regra 3).
    ///
    /// O aviso roda dentro da gravação da sessão, às vezes dentro de `applyRemote`, de que o coordenador está esperando a volta.
    /// Por isso aqui só se agenda uma tarefa: nada espera o coordenador.
    ///
    /// A sessão nova também recebe, pela última leitura dos coordenadores (`awaitingFirstFetch`), se o mural ainda espera a primeira
    /// busca (abre só para ver).
    private func attach(_ session: BoardWindowSession) {
        let id = session.boardID
        session.onPersisted = { [weak self] _, fromRemote in
            guard !fromRemote else { return }
            self?.scheduleSend(for: id)
            self?.onLocalSave?(id)
        }
        session.setAwaitingCloud(awaitingFirstFetch.contains(id))
    }

    /// Agenda o envio do mural para daqui a `sendDelay` (a menor entre ela e `liveSendDelay`, se o mural está em `liveBoards`); uma
    /// gravação nova antes disso cancela este e agenda outro.
    private func scheduleSend(for id: BoardID) {
        sendTasks[id]?.cancel()
        let delay = liveBoards.contains(id) ? min(sendDelay, Self.liveSendDelay) : sendDelay
        sendTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.sendPending(for: id)
        }
    }

    /// Pede ao coordenador o que falta enviar do mural (lê o que está gravado, não a janela), entrega ao motor e envia. Mural que
    /// nenhum banco acompanha não tem pendência e não faz nada. O mural fica em `sendingBoards` até os avisos serem relidos, para a
    /// interface passar de "Enviando…" direto ao estado final.
    ///
    /// No fim, depois de reler os avisos, chama `onBoardSent` se algum banco tinha mudanças e o envio dele voltou sem erro. Sem
    /// pendência (uma gravação só de zoom ou rolagem, por exemplo) ou com o envio falhando, não chama.
    private func sendPending(for id: BoardID) async {
        await startTask?.value
        beginSending(id)
        defer { endSending(id) }
        var sent = false
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            do {
                let changes = try await channel.coordinator.pendingChanges(for: id)
                guard !changes.isEmpty else { continue }
                try await channel.engine.add(changes)
                try await channel.engine.send()
                sent = true
            } catch {
                Self.log.error(
                    "Envio do mural no banco \(scope.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        await refreshIssues()
        if sent { onBoardSent?(id) }
    }

    /// Só toca em `sendingBoards` quando o mural entra no primeiro envio em andamento, para a interface não ser avisada à toa.
    private func beginSending(_ id: BoardID) {
        let running = sendsInFlight[id, default: 0]
        sendsInFlight[id] = running + 1
        if running == 0 { sendingBoards.insert(id) }
    }

    private func endSending(_ id: BoardID) {
        let remaining = (sendsInFlight[id] ?? 1) - 1
        guard remaining <= 0 else {
            sendsInFlight[id] = remaining
            return
        }
        sendsInFlight[id] = nil
        sendingBoards.remove(id)
    }

    // MARK: Avisos

    /// A pessoa já viu o aviso.
    func dismissNotice(_ id: UUID) {
        notices.removeAll { $0.id == id }
    }

    private func post(_ notice: CloudSyncNotice) {
        notices.append(notice)
        // Teto de avisos: os mais antigos saem, para a lista não crescer sem fim se a pessoa não os dispensar.
        if notices.count > Self.maxNotices { notices.removeFirst(notices.count - Self.maxNotices) }
        // O aviso é de um mural que deixou o iCloud neste Mac: o convite dele já não vale, e o Live Share sai da sessão dele.
        guard let id = notice.boardID else { return }
        if shareStates[id] != nil { shareStates[id] = nil }
        onBoardLeftCloud?(id)
    }

    /// Avisa a pessoa de um convite que não deu certo (preparar, aceitar ou abrir). Não é de um mural que saiu do iCloud: o convite
    /// dele, se houver, continua valendo.
    func postInvitationNotice(_ message: String) {
        post(CloudSyncNotice(message: message, title: "Convite do iCloud"))
    }

    /// Avisa a pessoa de um problema do Live Share. Não traz mural: não é um mural saindo do iCloud, então nada sai de `shareStates` e
    /// o Live Share não é chamado (`onBoardLeftCloud`).
    /// - Parameter requestAccessURL: o convite cujo acesso a pessoa pode pedir ao dono, quando o aviso é de falta de acesso.
    func postLiveShareNotice(_ message: String, requestAccessURL: URL? = nil) {
        post(CloudSyncNotice(message: message, title: "Live Share", requestAccessURL: requestAccessURL))
    }

    #if DEBUG
    /// Avisa a pessoa do resultado de `prepareSchema()`. Não traz mural, como o aviso do Live Share.
    func postSchemaNotice(_ message: String) {
        post(CloudSyncNotice(message: message, title: "Esquema do iCloud"))
    }
    #endif

    // MARK: Outro ambiente

    /// Quantos nomes de murais o aviso de `reportBoardsFromAnotherEnvironment()` traz; os demais viram "e mais N".
    private static let otherEnvironmentNameLimit = 5

    /// Avisa, num aviso só, dos murais salvos que têm `cloud` no manifesto e que nenhum banco acompanha. São os acompanhados pela outra
    /// cópia do app (desenvolvimento ou TestFlight): o estado deles ficou na pasta do outro ambiente (`SyncLocation`) e as zonas só
    /// existem lá, então nesta cópia eles não sincronizam.
    ///
    /// O app só o chama quando a pasta do estado é a do outro ambiente. Espera o início, para os coordenadores já terem lido os estados
    /// guardados. Com a sincronização desligada, ou se a lista de murais ou os estados não puderem ser lidos, não avisa nada.
    func reportBoardsFromAnotherEnvironment() async {
        await startTask?.value
        guard isEnabled else { return }
        let names: [String]
        do {
            var tracked = Set<BoardID>()
            for scope in Self.scopes {
                tracked.formUnion(try await coordinator(for: scope)?.boardIDs() ?? [])
            }
            names = try await registry.library.listSaved()
                .filter { $0.manifest.cloud != nil && !tracked.contains($0.manifest.id) }
                .map(\.manifest.name)
        } catch {
            Self.log.error("Murais de outro ambiente não conferidos: \(String(describing: error), privacy: .public)")
            return
        }
        guard !names.isEmpty else { return }
        let shown = names.prefix(Self.otherEnvironmentNameLimit).map { "‘\($0)’" }.joined(separator: ", ")
        let rest = names.count > Self.otherEnvironmentNameLimit ? " e mais \(names.count - Self.otherEnvironmentNameLimit)" : ""
        let intro = "Estes murais estão no iCloud de outra cópia do app (desenvolvimento ou TestFlight) e não sincronizam nesta: "
        post(CloudSyncNotice(message: "\(intro)\(shown)\(rest).", title: "iCloud de outro ambiente"))
    }

    // MARK: Convites

    /// Recebe os convites que uma busca trouxe. Voltam logo (o motor os entrega dentro do seu executor): o trabalho entra na fila,
    /// onde cada leva espera a anterior terminar.
    private func receive(_ shares: [ShareSummary], scope: CloudDatabaseScope) {
        let previous = shareChain
        shareChain = Task { [weak self] in
            await previous?.value
            await self?.apply(shares, scope: scope)
        }
    }

    /// Guarda cada convite em `shareStates` (o apagado sai) e, no banco compartilhado, passa ao mural o que o convite diz.
    ///
    /// Convite de mural que este banco não acompanha (recusado, ou que o motor não pôde adotar) não aparece em lugar nenhum e é
    /// ignorado. Não chama nada que espere o início (`track`, `fetch`): esta fila é esperada pela busca do fim dele.
    private func apply(_ shares: [ShareSummary], scope: CloudDatabaseScope) async {
        guard let channel = channels[scope] else { return }
        for share in shares {
            guard let id = CloudSchema.boardID(fromZoneName: share.zone.name) else { continue }
            if share.isDeleted {
                if shareStates[id] != nil { shareStates[id] = nil }
                continue
            }
            guard (try? await channel.coordinator.isTracking(id)) == true else { continue }
            if shareStates[id] != share { shareStates[id] = share }
            if scope == .shared { await adoptGrantedAccess(from: share, id: id, channel: channel) }
        }
        await refreshIssues()
    }

    /// No banco compartilhado, o convite diz o que esta pessoa pode fazer no mural e quem é o dono. O mural adotado começa só leitura
    /// e sem o nome do dono; quando o convite traz algo diferente do `cloud` do manifesto, o manifesto (pela sessão, que o grava,
    /// como `putInCloud`) e o coordenador (`startTracking`) passam a valer o novo, e o que estava pendente vai ao motor.
    ///
    /// Se o coordenador não aceita, o manifesto volta ao que era: o próximo convite tenta de novo, e os dois não ficam em desacordo.
    private func adoptGrantedAccess(from share: ShareSummary, id: BoardID, channel: Channel) async {
        let route = BoardRoute.saved(id)
        guard let current = (try? await registry.library.open(route))?.manifest.cloud, current.database == .shared else { return }
        var updated = current
        if let permission = share.currentUserPermission, permission != .owner { updated.permission = permission }
        if let owner = share.ownerDisplayName { updated.ownerDisplayName = owner }
        guard updated != current else { return }

        do {
            try await delivery.withSession(for: route) { session, _ in try await session.setCloud(updated) }
        } catch {
            Self.log.error("Convite não gravado no mural: \(String(describing: error), privacy: .public)")
            return
        }
        let pending: Set<PendingChange>
        do {
            pending = try await channel.coordinator.startTracking(id, cloud: updated)
        } catch {
            Self.log.error("Convite não aplicado ao coordenador: \(String(describing: error), privacy: .public)")
            try? await delivery.withSession(for: route) { session, _ in try await session.setCloud(current) }
            return
        }
        guard !pending.isEmpty else { return }
        do {
            try await channel.engine.add(pending)
            try await channel.engine.send()
        } catch {
            Self.log.error("Envio depois do convite: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Ações por papel

    /// O dono exclui o mural em todos os seus Macs: a zona sai do iCloud (e some para os convidados) e o pacote daqui vai para o
    /// Lixo, pelo caminho de "Excluir Mural". Nos outros Macs do dono e nos dos convidados, a busca que mostrar a zona apagada remove
    /// o pacote com um aviso.
    ///
    /// A zona é recusada e o mural deixa de ser acompanhado antes de a zona ser apagada: uma busca no meio, com a zona ainda no
    /// servidor, não a adota de novo (o pacote voltaria do Lixo), e o evento da zona apagada, que chega depois, não encontra o mural
    /// para remover. Cada passo pode ser repetido: se algo falhar no meio, tentar de novo termina o serviço.
    /// - Throws: `CloudSyncControllerError` (sincronização desligada, mural fora do iCloud ou que não é do dono) ou o que o
    ///   coordenador, o motor ou a biblioteca lançarem.
    func deleteEverywhere(_ id: BoardID) async throws {
        let (_, channel) = try await prepareAction(for: id, database: .private)
        try await stopSyncing(id, in: channel)
        try await channel.engine.deleteZone(for: id)
        try await trashPackage(of: id)
        await didLeave(id)
    }

    /// Quem recebeu o convite sai do mural compartilhado: o motor apaga o convite dela no iCloud (o dono e os outros convidados
    /// continuam com o mural) e o pacote daqui vai para o Lixo. Mesma ordem e mesma repetição segura de `deleteEverywhere`: enquanto o
    /// servidor não confirma, a busca que ainda mostrar a zona não a adota de novo.
    /// - Throws: `CloudSyncControllerError` (sincronização desligada, mural fora do iCloud ou que é do próprio dono) ou o que o
    ///   coordenador, o motor ou a biblioteca lançarem.
    func leaveShared(_ id: BoardID) async throws {
        let (cloud, channel) = try await prepareAction(for: id, database: .shared)
        try await stopSyncing(id, in: channel)
        try await channel.engine.leave(CloudZoneID(name: cloud.zoneName, ownerName: cloud.zoneOwnerName))
        try await trashPackage(of: id)
        await didLeave(id)
    }

    /// O dono tira o mural do iCloud: a zona é apagada (some para os convidados e para os outros Macs dele, onde a busca remove o
    /// pacote com um aviso) e o mural fica só neste Mac, sem `cloud` no manifesto. O `cloud` sai pela sessão, que o grava
    /// (`setCloud`), e por último: se a gravação falhar, o mural ainda mostra o iCloud e dá para tentar de novo.
    /// - Throws: como `deleteEverywhere`.
    func removeFromICloud(_ id: BoardID) async throws {
        let (_, channel) = try await prepareAction(for: id, database: .private)
        try await stopSyncing(id, in: channel)
        try await channel.engine.deleteZone(for: id)
        try await delivery.withSession(for: .saved(id)) { session, _ in try await session.setCloud(nil) }
        await didLeave(id)
    }

    /// Espera o início e confere o papel da pessoa no mural pelo `cloud` do manifesto, lido agora: o dono (banco privado) apaga a zona
    /// ou a tira do iCloud, e quem recebeu o convite (banco compartilhado) sai dele. Nada é tocado antes disto.
    private func prepareAction(
        for id: BoardID, database: BoardCloudInfo.Database
    ) async throws -> (cloud: BoardCloudInfo, channel: Channel) {
        guard isEnabled else { throw CloudSyncControllerError.disabled }
        await startTask?.value
        let route = BoardRoute.saved(id)
        guard let snapshot = try await registry.library.open(route) else { throw BoardLibraryError.unavailableRoute(route) }
        guard let cloud = snapshot.manifest.cloud else { throw CloudSyncControllerError.notInCloud }
        guard cloud.database == database else {
            throw database == .private ? CloudSyncControllerError.notOwner : CloudSyncControllerError.notGuest
        }
        return (cloud, try channel(for: database))
    }

    /// Para de acompanhar o mural neste Mac sem que uma busca o traga de volta: recusa a zona (até o servidor confirmar o apagamento)
    /// e esquece o estado, nesta ordem, porque a recusa lê o estado. O envio agendado do mural não tem mais o que enviar.
    private func stopSyncing(_ id: BoardID, in channel: Channel) async throws {
        sendTasks[id]?.cancel()
        sendTasks[id] = nil
        try await channel.coordinator.declineZone(of: id)
        try await channel.coordinator.stopTracking(id)
    }

    /// Fecha a aba (se aberta) e manda o pacote para o Lixo, pelo caminho de "Excluir Mural", na fila serial das entregas: não corre
    /// junto com uma junção ou uma colagem no mesmo mural. Pacote que já não existe é o que se queria.
    private func trashPackage(of id: BoardID) async throws {
        let route = BoardRoute.saved(id)
        let outcome: Result<Void, any Error> = await delivery.serially { [self] in
            do {
                if let tabs = delivery.tabs {
                    try await tabs.deleteBoard(route)
                } else {
                    await registry.close(id)
                    try await registry.library.deleteBoard(route)
                }
                return .success(())
            } catch BoardLibraryError.unavailableRoute {
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try outcome.get()
    }

    /// O mural já não é acompanhado aqui: o convite dele sai de `shareStates` (depois dos que já estavam a caminho, para nenhum o
    /// devolver), `onBoardLeftCloud` avisa e os avisos são relidos. O aviso vem antes da releitura, que pode esperar um evento do
    /// coordenador em andamento: o Live Share não precisa esperar por ela para sair da sessão.
    private func didLeave(_ id: BoardID) async {
        await shareChain?.value
        if shareStates[id] != nil { shareStates[id] = nil }
        onBoardLeftCloud?(id)
        await refreshIssues()
    }

    // MARK: Aceitar convite

    /// A pessoa abriu o link de um convite: o sistema entrega o `CKShare.Metadata` ao delegado do app. Espera o início e segue a
    /// decisão de `ShareAcceptance`: o convite que não vale vira aviso; a dona do mural abre o próprio mural; os demais aceitam o
    /// convite no iCloud (se ainda não aceito), adotam o mural neste Mac e o abrem numa aba. Qualquer erro vira aviso.
    ///
    /// Só com o iCloud de verdade (`.cloudKit`): o iCloud falso dos testes de interface não tem convites do sistema. O aceite não
    /// tem teste automático (o convite é do CloudKit de verdade); só se confere com duas contas do iCloud.
    func acceptShare(_ metadata: CKShare.Metadata) async {
        guard let container = cloudContainer else { return }
        await start()
        let zone = CloudZoneID(metadata.share.recordID.zoneID)
        let decision = ShareAcceptance.decide(
            container: metadata.containerIdentifier, appContainer: Self.containerIdentifier,
            isZoneWide: metadata.share.recordID.recordName == CKRecordNameZoneWideShare, zoneName: zone.name,
            role: metadata.participantRole, status: metadata.participantStatus)
        do {
            switch decision {
            case .reject(let rejection):
                postInvitationNotice(rejection.message)
            case .openOwn(let id):
                await openOwnBoard(id)
            case .adoptOnly(let id):
                try await adoptInvited(metadata, zone: zone, id: id)
            case .acceptAndAdopt(let id):
                _ = try await container.accept(metadata)
                try await adoptInvited(metadata, zone: zone, id: id)
            }
        } catch {
            Self.log.error("Convite não aceito: \(String(describing: error), privacy: .public)")
            postInvitationNotice("Não foi possível aceitar o convite: \(error.localizedDescription)")
        }
    }

    /// A dona abriu o link do próprio mural: abre a aba dele, se o mural está neste Mac.
    private func openOwnBoard(_ id: BoardID) async {
        guard (try? await registry.library.open(.saved(id))) != nil else {
            postInvitationNotice("Este mural é seu, mas ainda não está neste Mac.")
            return
        }
        await showBoard(id, fallbackTitle: nil)
    }

    /// Adota neste Mac o mural do convite aceito: a zona recusada antes (a pessoa tinha saído do mural) volta a valer; o pacote
    /// provisório nasce com o título do convite e a permissão que ele dá; a busca traz o conteúdo; e o mural abre numa aba. Se o
    /// motor do banco compartilhado já adotou a zona por conta própria, `adoptZone` a reconhece (`.alreadyTracked`) e a permissão
    /// certa chega com o convite buscado (`adoptGrantedAccess`).
    private func adoptInvited(_ metadata: CKShare.Metadata, zone: CloudZoneID, id: BoardID) async throws {
        let channel = try channel(for: .shared)
        let summary = ShareSummary(metadata.share)
        let cloud = ShareAcceptance.cloudInfo(
            zone: zone, ownerName: Self.displayName(of: metadata.ownerIdentity) ?? summary.ownerDisplayName,
            permission: metadata.participantPermission)
        try await channel.coordinator.undeclineZone(zone)
        switch try await channel.coordinator.adoptZone(zone, cloud: cloud, name: summary.title) {
        case .adopted, .alreadyTracked:
            break
        case .conflict:
            postInvitationNotice("Este Mac já tem um mural com o mesmo identificador, e ele não foi substituído pelo convite.")
            return
        case .declined, .notABoardZone:
            postInvitationNotice("Não foi possível adotar o mural deste convite.")
            return
        }
        await fetch()
        await showBoard(id, fallbackTitle: summary.title)
    }

    /// Abre o mural numa aba (ou vai para a aba dele) e traz a janela para a frente, com o nome gravado no pacote.
    private func showBoard(_ id: BoardID, fallbackTitle: String?) async {
        let route = BoardRoute.saved(id)
        let name = (try? await registry.library.open(route))?.manifest.name ?? fallbackTitle
        guard let tabs = delivery.tabs else { return }
        tabs.open(route, title: name)
        tabs.showWindow()
    }

    /// O nome de uma pessoa do iCloud, no formato da região; `nil` se o iCloud não deu nome.
    private static func displayName(of identity: CKUserIdentity) -> String? {
        guard let name = identity.nameComponents?.formatted(), !name.isEmpty else { return nil }
        return name
    }

    // MARK: Entrar pelo Live Share

    private static let noAccessMessage = "Você ainda não tem acesso a este mural. Peça acesso a quem compartilhou."

    /// A pessoa entrou num Live Share de um mural que não está neste Mac, e a atividade trouxe o endereço do convite do iCloud. Lê o
    /// convite: quem não está nele (ou foi removido) recebe o aviso com o pedido de acesso (`requestAccess(to:)`); quem está aceita o
    /// convite e adota o mural (`acceptShare(_:)`, que também abre a aba).
    ///
    /// Só com o iCloud de verdade (`.cloudKit`); nos outros modos devolve `false`. Não tem teste automático: o convite é do CloudKit e
    /// só se confere com duas contas do iCloud.
    /// - Returns: o mural do convite ficou neste Mac, no iCloud.
    func acceptShare(at url: URL) async -> Bool {
        guard mode == .cloudKit, let container = cloudContainer else { return false }
        let metadata: CKShare.Metadata
        do {
            metadata = try await container.shareMetadata(for: url)
        } catch {
            Self.log.error("Convite do Live Share não lido: \(String(describing: error), privacy: .public)")
            postLiveShareNotice(Self.noAccessMessage, requestAccessURL: url)
            return false
        }
        guard metadata.participantStatus != .unknown, metadata.participantStatus != .removed else {
            postLiveShareNotice(Self.noAccessMessage, requestAccessURL: url)
            return false
        }
        await acceptShare(metadata)
        guard let id = CloudSchema.boardID(fromZoneName: metadata.share.recordID.zoneID.zoneName) else { return false }
        return (try? await registry.library.open(.saved(id)))?.manifest.cloud != nil
    }

    /// Pede ao dono do mural acesso ao convite (a pessoa que abriu o Live Share não está nele) e avisa o resultado. Só com o iCloud de
    /// verdade; nos outros modos não faz nada. Também sem teste automático: o pedido é do CloudKit.
    func requestAccess(to url: URL) async {
        guard mode == .cloudKit, let container = cloudContainer else { return }
        switch await Self.requestAccessResult(for: url, in: container) {
        case .success:
            postLiveShareNotice("Pedido de acesso enviado. Quando quem compartilhou aceitar, o convite chega a você.")
        case .failure(let error):
            Self.log.error("Pedido de acesso não enviado: \(String(describing: error), privacy: .public)")
            postLiveShareNotice("Não foi possível pedir acesso: \(error.localizedDescription)")
        }
    }

    /// Roda o pedido de acesso e espera o resultado. Fora do Main Actor: o bloco do CloudKit volta numa fila qualquer.
    private nonisolated static func requestAccessResult(for url: URL, in container: CKContainer) async -> Result<Void, any Error> {
        await withCheckedContinuation { continuation in
            let operation = CKShareRequestAccessOperation(shareURLs: [url])
            operation.shareAccessRequestResultBlock = { continuation.resume(returning: $0) }
            container.add(operation)
        }
    }

    // MARK: Convite de teste

    /// **Só do iCloud falso** (`.inMemory`, os testes de interface): convida o `testGuest` para editar o mural, para esses testes terem
    /// um mural compartilhado sem o CloudKit. Mural ainda só deste Mac é posto no iCloud antes (`putInCloud`). Depois busca de novo,
    /// e `shareStates` passa a ter o convite. Chamar de novo não muda nada.
    /// - Throws: `CloudSyncControllerError.testOnly` fora do iCloud falso, `.notASavedBoard` para o rascunho de exemplo, `.notOwner`
    ///   para mural recebido de outra pessoa, ou o que `putInCloud` e o iCloud falso lançarem.
    func inviteTestGuest(to route: BoardRoute) async throws {
        guard let fakeCloud, isEnabled else { throw CloudSyncControllerError.testOnly }
        guard case .saved(let id) = route else { throw CloudSyncControllerError.notASavedBoard }
        await startTask?.value
        guard let snapshot = try await registry.library.open(route) else { throw BoardLibraryError.unavailableRoute(route) }
        if let cloud = snapshot.manifest.cloud {
            guard cloud.database == .private else { throw CloudSyncControllerError.notOwner }
        } else {
            try await putInCloud(route)
        }
        try await fakeCloud.cloud.share(
            zone: CloudSchema.zoneName(for: id), owner: fakeCloud.user, with: Self.testGuest, permission: .readWrite)
        await fetch()
    }

    // MARK: Conta do iCloud

    /// Lê a conta agora e de novo a cada `CKAccountChanged` (entrar ou sair do iCloud nos Ajustes do Sistema). O fim do controlador
    /// encerra o laço na notificação seguinte: a tarefa só segura o controlador por um instante, a cada leitura.
    private func observeAccount(of container: CKContainer) {
        accountTask?.cancel()
        accountTask = Task { @MainActor [weak self] in
            // O iterador nasce antes da primeira leitura: um `CKAccountChanged` que chegue durante ela fica na fila em vez de se perder.
            let iterator = NotificationCenter.default.notifications(named: .CKAccountChanged).makeAsyncIterator()
            await self?.refreshAccount(of: container)
            while await iterator.next() != nil {
                guard let self else { return }
                await self.refreshAccount(of: container)
            }
        }
    }

    private func refreshAccount(of container: CKContainer) async {
        // Outra conta pode ter entrado: o `userRecordName` guardado talvez já não seja desta pessoa.
        cachedUserRecordName = nil
        do {
            let available = try await container.accountStatus() == .available
            if accountAvailable != available { accountAvailable = available }
        } catch {
            Self.log.error("Conta do iCloud não lida: \(String(describing: error), privacy: .public)")
        }
    }

    /// O `userRecordName` da pessoa deste Mac no iCloud: o Live Share o manda aos outros para conferirem quem entra. Com o iCloud
    /// falso é o usuário dele; com o de verdade vem de `CKContainer.userRecordID()`, lido uma vez e guardado (uma troca de conta o
    /// esquece). `nil` com a sincronização desligada ou se o iCloud não o deu agora (sem conta, sem rede): a próxima chamada tenta de
    /// novo.
    ///
    /// O caminho do iCloud de verdade não tem teste automático: o registro de usuário é do CloudKit e só se confere com uma conta do
    /// iCloud.
    func currentUserRecordName() async -> String? {
        if let fakeCloud { return fakeCloud.user }
        if let cachedUserRecordName { return cachedUserRecordName }
        guard let container = cloudContainer, let recordName = try? await container.userRecordID().recordName else { return nil }
        cachedUserRecordName = recordName
        return recordName
    }

    // MARK: Compartilhamento do sistema

    /// A interface de compartilhamento do sistema grava e apaga o convite (`CKShare`) por conta própria, sem passar pelo motor: o
    /// observador avisa quando a pessoa para de compartilhar o mural (o mural continua no iCloud do dono) ou salva um convite. Os
    /// blocos rodam numa fila do observador, fora do Main Actor, e voltam por uma tarefa; o convite então segue o caminho dos que a
    /// busca traz (`receive`). Nos outros Macs, o convite apagado chega na busca (`ShareSummary.isDeleted`).
    private func observeSystemSharing(in container: CKContainer) {
        let observer = CKSystemSharingUIObserver(container: container)
        observer.systemSharingUIDidStopSharingBlock = { [weak self] recordID, result in
            let zone = CloudZoneID(recordID.zoneID)
            Task { @MainActor [weak self] in
                switch result {
                case .success:
                    self?.systemSharingDidStop(in: zone)
                case .failure(let error):
                    Self.log.error("Convite não apagado pelo sistema: \(String(describing: error), privacy: .public)")
                }
            }
        }
        observer.systemSharingUIDidSaveShareBlock = { [weak self] _, result in
            // O resumo sai do `CKShare` aqui, na fila do observador: só ele atravessa para o Main Actor.
            let summary = result.map { ShareSummary($0) }
            Task { @MainActor [weak self] in
                switch summary {
                case .success(let share):
                    self?.systemSharingDidSave(share)
                case .failure(let error):
                    Self.log.error("Convite não gravado pelo sistema: \(String(describing: error), privacy: .public)")
                }
            }
        }
        sharingObserver = observer
    }

    /// A pessoa parou de compartilhar o mural pela interface do sistema, que apagou o convite: ele sai de `shareStates`.
    func systemSharingDidStop(in zone: CloudZoneID) {
        receive([ShareSummary(zone: zone, isDeleted: true)], scope: Self.scope(of: zone))
    }

    /// A interface do sistema gravou o convite (alguém foi convidado, ou a permissão mudou), ou o `ShareService` o criou ou o releu:
    /// `shareStates` passa a ter o resumo dele.
    func systemSharingDidSave(_ share: ShareSummary) {
        receive([share], scope: Self.scope(of: share.zone))
    }

    /// Relê o convite do mural agora (quem foi convidado, a permissão e o endereço), sem esperar a próxima busca: o Live Share confere
    /// com ele quem pode entrar na sessão. Quando volta, `shareStates` já tem o convite relido, porque a fila dos convites foi esperada.
    ///
    /// Com o iCloud falso é uma busca (`fetch()`). Com o de verdade, lê o `cloud` do manifesto e busca o `CKShare` da zona (o registro
    /// `CKRecordNameZoneWideShare`) no banco do papel da pessoa: o privado para o dono, o compartilhado para quem recebeu o convite;
    /// ele segue o mesmo caminho do convite que a interface do sistema grava (`systemSharingDidSave`). Mural sem `cloud` no manifesto,
    /// ou zona sem convite, não muda nada. Um erro do iCloud vai ao registro do sistema, nunca a quem chama. Com a sincronização
    /// desligada, não faz nada.
    ///
    /// O caminho do iCloud de verdade não tem teste automático: o convite é do CloudKit e só se confere com duas contas do iCloud.
    func refreshShare(for id: BoardID) async {
        if fakeCloud != nil {
            await fetch()
            return
        }
        guard let container = cloudContainer else { return }
        await startTask?.value
        guard let cloud = (try? await registry.library.open(.saved(id)))?.manifest.cloud else { return }
        let zoneID = CKRecordZone.ID(zoneName: cloud.zoneName, ownerName: cloud.zoneOwnerName)
        let recordID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let database = cloud.database == .private ? container.privateCloudDatabase : container.sharedCloudDatabase
        do {
            guard let share = try await database.record(for: recordID) as? CKShare else { return }
            systemSharingDidSave(ShareSummary(share))
            await shareChain?.value
        } catch {
            Self.log.error("Convite do mural não relido: \(String(describing: error), privacy: .public)")
        }
    }

    /// O banco de uma zona pelo dono dela: a própria pessoa é o dono no privado; no compartilhado, outra.
    private static func scope(of zone: CloudZoneID) -> CloudDatabaseScope {
        zone.ownerName == CloudZoneID.defaultOwnerName ? .private : .shared
    }

    #if DEBUG
    // MARK: Esquema do iCloud

    /// **Só nas compilações de desenvolvimento.** Prepara o esquema do iCloud para ser publicado em produção: grava um mural de exemplo
    /// com todos os tipos de registro e todas as chaves (`CloudSchemaSample`) e apaga a zona em seguida.
    ///
    /// O CloudKit de desenvolvimento cria o esquema na primeira gravação de cada campo, mas a produção (TestFlight e loja) só aceita o
    /// que foi publicado no CloudKit Console (Deploy Schema Changes). Rode antes de cada TestFlight ou envio à loja que traga campo ou
    /// tipo de registro novo e, depois, publique o esquema no Console.
    ///
    /// A zona se chama `esquema-<UUID>`, e não `mural-<UUID>`: com o nome de mural, o motor de sincronização deste mesmo app a adotaria
    /// como um mural recebido. O esquema é do container, e não da zona, então o resultado é o mesmo. Se o app fechar no meio, a zona
    /// fica no iCloud (o app a ignora) e pode ser apagada no CloudKit Console.
    ///
    /// Não tem teste automático: grava no CloudKit de verdade, e só se confere com uma conta do iCloud.
    /// - Throws: `CloudSyncControllerError.disabled` fora do modo `.cloudKit`; ou o primeiro erro do CloudKit ao criar a zona, gravar
    ///   os registros ou apagar a zona. A zona é apagada também quando a gravação falha.
    func prepareSchema() async throws {
        guard mode == .cloudKit, let container = cloudContainer else { throw CloudSyncControllerError.disabled }
        let database = container.privateCloudDatabase
        let zoneID = CloudZoneID(name: "esquema-\(UUID().uuidString)").ckZoneID
        let mediaFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: mediaFile) }
        try Data("Mural".utf8).write(to: mediaFile)

        _ = try await database.save(CKRecordZone(zoneID: zoneID))
        do {
            let records = try CloudSchemaSample.records(in: CloudZoneID(zoneID), mediaFile: mediaFile).map { try $0.makeCKRecord() }
            let result = try await database.modifyRecords(saving: records, deleting: [])
            if let error = Self.firstError(in: result.saveResults, order: records.map(\.recordID)) { throw error }
        } catch {
            // O erro que vale é o da gravação: se a zona também não for apagada, só se registra.
            do {
                try await database.deleteRecordZone(withID: zoneID)
            } catch let cleanupError {
                Self.log.error("Zona do esquema não apagada: \(String(describing: cleanupError), privacy: .public)")
            }
            throw error
        }
        try await database.deleteRecordZone(withID: zoneID)
        Self.log.notice("Esquema do iCloud gravado no ambiente de desenvolvimento")
    }

    /// O primeiro erro dos resultados, na ordem dos registros. Numa gravação atômica, a falha de um registro faz os outros voltarem
    /// com `batchRequestFailed`: esse só vale se não houver a causa.
    private static func firstError(in results: [CKRecord.ID: Result<CKRecord, any Error>], order: [CKRecord.ID]) -> (any Error)? {
        let errors = order.compactMap { id -> (any Error)? in
            if case .failure(let error)? = results[id] { return error }
            return nil
        }
        return errors.first { ($0 as? CKError)?.code != .batchRequestFailed } ?? errors.first
    }
    #endif

    // MARK: Interno

    /// O coordenador de um banco, para quem precisa falar com ele direto (os testes, e a depuração da 5c).
    func coordinator(for scope: CloudDatabaseScope) -> BoardSyncCoordinator? {
        channels[scope]?.coordinator
    }

    private func channel(for database: BoardCloudInfo.Database) throws -> Channel {
        guard let scope = CloudDatabaseScope(rawValue: database.rawValue), let channel = channels[scope] else {
            throw CloudSyncControllerError.disabled
        }
        return channel
    }

    /// Lê de novo os avisos dos coordenadores, um por mural, e põe em só leitura as janelas dos murais que ainda esperam a primeira
    /// busca, tirando as que já a receberam.
    ///
    /// A espera vem da consulta própria dos coordenadores (`boardsAwaitingFirstFetch`), e não do aviso de maior prioridade: um
    /// `.localSaveFailed` esconderia `.awaitingFirstFetch`, e o mural continua sendo um pacote provisório. A consulta vem antes dos
    /// avisos porque espera o evento em andamento do coordenador: depois dela, o que ele gravou já vale também para `issues()`. Por
    /// isso este método nunca pode ser chamado, nem esperado, de dentro de um aviso do host (`applyRemote`), que roda durante um
    /// evento: o aviso da ponte só agenda `scheduleRefresh()`.
    private func refreshIssues() async {
        var awaiting = Set<BoardID>()
        var readAwaiting = true
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            do {
                awaiting.formUnion(try await channel.coordinator.boardsAwaitingFirstFetch())
            } catch {
                // Sem a leitura, as janelas ficam como estão: um erro passageiro não deve liberar a edição de um pacote provisório.
                readAwaiting = false
                Self.log.error(
                    "Primeira busca no banco \(scope.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        var all: [BoardID: SyncIssue] = [:]
        for scope in Self.scopes {
            guard let channel = channels[scope] else { continue }
            all.merge(await channel.coordinator.issues()) { first, _ in first }
        }
        if all != issues { issues = all }
        guard readAwaiting else { return }
        awaitingFirstFetch = awaiting
        for session in openSessions.live { session.setAwaitingCloud(awaiting.contains(session.boardID)) }
    }

    /// Pede para reler os avisos depois de uma junção que o motor fez por conta própria, como a busca completa que o motor do CloudKit
    /// agenda ao adotar uma zona (o controlador não a provocou). Só agenda: o aviso da ponte chega durante um evento do coordenador, e
    /// a leitura espera esse evento terminar. Avisos seguidos (um por zona, um por lote) viram uma leitura só: com uma em andamento,
    /// apenas se marca que falta outra depois.
    private func scheduleRefresh() {
        guard refreshTask == nil else {
            refreshAgain = true
            return
        }
        refreshTask = Task { @MainActor [weak self] in
            while let self {
                self.refreshAgain = false
                await self.refreshIssues()
                guard self.refreshAgain else {
                    self.refreshTask = nil
                    return
                }
            }
        }
    }
}

enum CloudSyncControllerError: LocalizedError, Equatable {
    /// A sincronização está desligada (`CloudSyncMode.off`).
    case disabled
    /// Só mural salvo vai ao iCloud: o rascunho de exemplo ainda não é um mural da pessoa.
    case notASavedBoard
    /// O mural já tem `cloud` no manifesto (já está no iCloud, ou veio de um convite).
    case alreadyInCloud
    /// O mural não tem `cloud` no manifesto: não está no iCloud.
    case notInCloud
    /// A ação é do dono do mural (banco privado), e este é de outra pessoa.
    case notOwner
    /// A ação é de quem recebeu o convite (banco compartilhado), e este mural é do dono.
    case notGuest
    /// O convidado de teste só existe no iCloud falso dos testes de interface.
    case testOnly

    /// O texto que o alerta da janela mostra.
    var errorDescription: String? {
        switch self {
        case .disabled: "A sincronização com o iCloud está desligada neste Mac."
        case .notASavedBoard: "Salve o mural antes de pô-lo no iCloud."
        case .alreadyInCloud: "Este mural já está no iCloud."
        case .notInCloud: "Este mural não está no iCloud."
        case .notOwner: "Só quem criou o mural pode fazer isso."
        case .notGuest: "Este mural é seu, e não um convite recebido."
        case .testOnly: "O convidado de teste só existe no iCloud falso dos testes."
        }
    }
}
