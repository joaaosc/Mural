import Foundation
import MuralKit
import MuralSync
import os

/// A ponte entre o coordenador de sincronização (um actor, fora da tela) e as sessões de janela do app (Main Actor).
///
/// O protocolo `BoardSyncHost` é `Sendable` e as sessões não são: este tipo vive no Main Actor, que o torna `Sendable`, e o
/// coordenador o chama com `await`. Cada método do protocolo leva `@MainActor` explícito: sem isso o compilador trata o método
/// como não isolado e recusa tocar nas sessões.
///
/// Quem guarda a ponte é o coordenador, e ela não guarda o controlador (só um fecho fraco para os avisos): não há ciclo que
/// impeça o controlador de sair da memória.
///
/// Nunca existem duas `BoardWindowSession` do mesmo mural, e nada aqui grava um mural direto pelo `BoardSessionRegistry`: tudo o
/// que muda um mural passa por `BoardDelivery.withSession(for:perform:)`, que escolhe a sessão certa e entra na mesma fila das
/// entregas do painel.
@MainActor
final class CloudSyncBridge: BoardSyncHost {
    private static let log = Logger(subsystem: "com.joaocosta.Mural", category: "Sincronização")

    private let scope: CloudDatabaseScope
    private let registry: BoardSessionRegistry
    private let delivery: BoardDelivery
    private let openSessions: OpenBoardSessions
    private let notify: @MainActor (CloudSyncNotice) -> Void
    private let didApplyRemote: @MainActor () -> Void
    private let didAdoptSharedBoard: @MainActor (BoardID) -> Void
    private let availableCapacity: @Sendable (URL) -> UInt64?
    /// Os murais cujo aviso de falta de espaço já foi dado: a busca seguinte, a cada volta do app, não o repete até uma cópia passar.
    private var diskFullBoards = Set<BoardID>()

    /// - Parameters:
    ///   - scope: o banco do coordenador que usa esta ponte; vale quando o manifesto do mural não diz o banco.
    ///   - delivery: quem escolhe a sessão do mural e guarda a fila serial; a aba vem de `delivery.tabs`.
    ///   - notify: recebe os avisos para a pessoa.
    ///   - didApplyRemote: avisa que uma junção do iCloud foi gravada, para o controlador reler o estado dos murais: a busca que o
    ///     motor do CloudKit faz sozinho depois de adotar uma zona não passa por ele. Roda durante um evento do coordenador, que espera
    ///     `applyRemote` voltar: só pode agendar trabalho, nunca esperar o coordenador (travaria os dois).
    ///   - didAdoptSharedBoard: avisa que nasceu neste Mac o pacote de um mural de outra pessoa (banco compartilhado), antes de
    ///     qualquer janela, para o app o pôr sem buscas na internet (`CloudSyncController.onInvitedBoardAdopted`).
    ///   - availableCapacity: o espaço livre do disco de uma pasta; os testes o trocam.
    init(
        scope: CloudDatabaseScope,
        registry: BoardSessionRegistry,
        delivery: BoardDelivery,
        openSessions: OpenBoardSessions = .shared,
        notify: @escaping @MainActor (CloudSyncNotice) -> Void,
        didApplyRemote: @escaping @MainActor () -> Void = {},
        didAdoptSharedBoard: @escaping @MainActor (BoardID) -> Void = { _ in },
        availableCapacity: @escaping @Sendable (URL) -> UInt64? = CloudSyncBridge.freeCapacity
    ) {
        self.scope = scope
        self.registry = registry
        self.delivery = delivery
        self.openSessions = openSessions
        self.notify = notify
        self.didApplyRemote = didApplyRemote
        self.didAdoptSharedBoard = didAdoptSharedBoard
        self.availableCapacity = availableCapacity
    }

    // MARK: Mural local

    /// O mural como foi gravado pela última vez, nunca o `model.board` com edições ainda não gravadas (regra 1): o que sobe ao
    /// iCloud já está no disco, e um travamento do app não o desfaz depois.
    ///
    /// Com uma janela do mural aberta (aba ou avulsa) que já tem um mural gravado, vale o dela; senão, o do disco. Uma janela que
    /// abriu com mudanças ainda fora do disco (`lastPersistedBoard == nil`) também cai no disco.
    ///
    /// `nil` enquanto o arquivo tem diagrama que não pôde ser lido: comparado com a base, o mural sem ele mandaria apagá-lo do iCloud.
    /// Volta a valer quando a pessoa remove esses diagramas e o mural é gravado.
    @MainActor
    func localBoard(_ id: BoardID) async -> LocalBoardSnapshot? {
        if let session = openSessions.live.first(where: { $0.boardID == id && !$0.isClosed && $0.lastPersistedBoard != nil }),
            let board = session.lastPersistedBoard, let domainSession = session.domainSession
        {
            guard board.unreadableDiagramCount == 0 else { return nil }
            // O mural e o nome são lidos antes de qualquer espera: a sessão pode gravar de novo durante ela.
            let name = session.manifestName
            let package = await domainSession.repository.packageURL(for: id)
            return LocalBoardSnapshot(name: name, board: board, itemsDirectory: BoardStore(directory: package).itemsDirectory)
        }

        let route = BoardRoute.saved(id)
        let library = registry.library
        do {
            guard let snapshot = try await library.open(route), snapshot.board.unreadableDiagramCount == 0 else { return nil }
            let package = try await library.repository(for: route).packageURL(for: id)
            return LocalBoardSnapshot(
                name: snapshot.manifest.name, board: snapshot.board, itemsDirectory: BoardStore(directory: package).itemsDirectory)
        } catch {
            Self.log.error(
                "Mural \(id.rawValue.uuidString, privacy: .public) não lido do disco: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    // MARK: Receber

    /// Põe os arquivos que chegaram em `Items/` e entrega o resto à sessão de janela do mural, que junta e grava antes de voltar
    /// (regra 2). Os arquivos vão primeiro: o cartão que chegou apareceria sem a mídia se a ordem fosse a outra.
    ///
    /// Qualquer falha (mural que não abre, arquivo que não copia, gravação que não passa) é lançada: o coordenador mantém o estado
    /// antigo e marca o mural para uma busca completa.
    ///
    /// Se o nome mudou, avisa a barra lateral: o mural adotado nasce com um nome provisório, e o verdadeiro chega na primeira busca.
    /// Depois de gravar, avisa o controlador (`didApplyRemote`); se algo falhar antes, nada é avisado.
    @MainActor
    func applyRemote(_ id: BoardID, received: ReceivedChanges) async throws {
        let renamed = try await delivery.withSession(for: .saved(id)) { [self] session, _ in
            let previousName = session.manifestName
            try await copyFiles(received.files, into: session)
            try await session.applyRemote(received)
            return session.manifestName != previousName
        }
        if renamed { delivery.tabs?.libraryDidChange() }
        didApplyRemote()
    }

    /// Copia para `Items/` do mural cada arquivo que ainda não está lá. Um nome que já existe tem o mesmo conteúdo (o nome vem do
    /// conteúdo), então não é sobrescrito. A cópia vai para um nome provisório e depois é renomeada: uma queda no meio não deixa
    /// um arquivo pela metade com o nome final, que nunca seria refeito.
    ///
    /// Antes, confere o espaço livre para o que vai ser copiado de fato (os arquivos que ainda não estão em `Items/`), com um quinto
    /// do espaço livre de reserva, como a importação de Fotos. Sem espaço, nada é copiado e a pessoa recebe um aviso que diz o
    /// motivo (uma vez, até uma cópia passar); o mural fica com o aviso de gravação que falhou e é buscado de novo sozinho.
    private func copyFiles(_ files: [String: URL], into session: BoardWindowSession) async throws {
        guard !files.isEmpty else { return }
        guard let domainSession = session.domainSession else { throw BoardSyncApplyError.unavailable }
        let package = await domainSession.repository.packageURL(for: session.boardID)
        let copied: Bool
        do {
            copied = try await Self.copyFiles(files, intoPackage: package, availableCapacity: availableCapacity)
        } catch {
            throw BoardSyncApplyError.saveFailed(ErrorMessage.message(for: error))
        }
        guard copied else {
            if diskFullBoards.insert(session.boardID).inserted {
                notify(
                    CloudSyncNotice(
                        message: String(
                            localized:
                                "Falta espaço em disco neste Mac para receber os arquivos do mural “\(session.manifestName)” que chegaram do iCloud. Libere espaço: o mural é buscado de novo sozinho.",
                            comment: "Aviso de iCloud: o disco está cheio; o valor é o nome do mural"),
                        title: String(localized: "Sem espaço em disco", comment: "Título do aviso de que o disco do Mac está cheio")))
            }
            throw BoardSyncApplyError.saveFailed(
                String(
                    localized: "falta espaço em disco neste Mac",
                    comment: "Motivo, em minúsculas, que completa o erro de gravação do que veio do iCloud"))
        }
        diskFullBoards.remove(session.boardID)
    }

    /// O trabalho de arquivo de `copyFiles(_:into:)`, fora do Main Actor: um vídeo que chega do iCloud pode ter centenas de megabytes,
    /// e copiá-lo na linha principal congelaria as janelas. `false` quando falta espaço (nada é copiado); erro de arquivo é lançado.
    @concurrent
    private nonisolated static func copyFiles(
        _ files: [String: URL], intoPackage package: URL, availableCapacity: @Sendable (URL) -> UInt64?
    ) async throws -> Bool {
        let items = BoardStore(directory: package).itemsDirectory
        let manager = FileManager.default
        let needed = files.reduce(UInt64(0)) { total, file in
            let destination = items.appendingPathComponent(file.key, isDirectory: false)
            guard BoardRepository.isSafeAssetName(file.key), !manager.fileExists(atPath: destination.path) else { return total }
            return total + UInt64((try? file.value.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        // O pacote existe; `Items/` pode ainda não existir, e a leitura numa pasta que não existe não diria nada.
        guard hasRoom(forCopying: needed, availableCapacity: availableCapacity(package)) else { return false }
        try manager.createDirectory(at: items, withIntermediateDirectories: true)
        for (name, source) in files.sorted(by: { $0.key < $1.key }) {
            // O domínio já recusa nome inseguro; conferir de novo custa pouco e impede sair de `Items/`.
            guard BoardRepository.isSafeAssetName(name) else { continue }
            let destination = items.appendingPathComponent(name, isDirectory: false)
            guard !manager.fileExists(atPath: destination.path) else { continue }
            // `.<UUID>.partial`: o nome que a varredura de `Items/` (`ItemImporter.sweep`) reconhece e apaga se sobrar.
            let partial = items.appendingPathComponent(".\(UUID().uuidString).partial", isDirectory: false)
            do {
                try manager.copyItem(at: source, to: partial)
                try manager.moveItem(at: partial, to: destination)
            } catch {
                try? manager.removeItem(at: partial)
                throw error
            }
        }
        return true
    }

    /// Se cabem `bytes` no disco deixando um quinto do espaço livre de reserva. Sem saber o espaço livre (`nil`), não impede: parar
    /// a sincronização por uma leitura que falhou seria pior.
    nonisolated static func hasRoom(forCopying bytes: UInt64, availableCapacity: UInt64?) -> Bool {
        guard let availableCapacity else { return true }
        return bytes <= availableCapacity - availableCapacity / 5
    }

    /// O espaço livre do disco de `url`, lido na hora: numa cópia da URL sem os valores que ela guarda de uma leitura anterior.
    nonisolated static func freeCapacity(at url: URL) -> UInt64? {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return BoardPortablePackageService.defaultAvailableCapacity(fresh)
    }

    // MARK: Mural novo

    /// O nome do pacote adotado até a primeira busca trazer o verdadeiro.
    /// Gravado como nome do pacote (não é só exibição): a primeira busca o troca pelo nome verdadeiro.
    private static var provisionalName: String {
        String(
            localized: "Mural do iCloud",
            comment: "Nome provisório de um mural que veio do iCloud, até a primeira busca trazer o nome verdadeiro")
    }

    /// Cria o pacote local do mural que já existe no iCloud e este Mac ainda não tem (convite aceito, ou mural do dono vindo de outro
    /// Mac dele): vazio, com o `id` da zona e o `cloud` no manifesto. Ainda não há sessão nem aba desse mural, então nada passa pela
    /// fila das entregas; a barra lateral é avisada para mostrá-lo.
    ///
    /// O mural de outra pessoa (banco compartilhado) é avisado a `didAdoptSharedBoard` aqui, onde o pacote nasce: vale para o convite
    /// aceito neste Mac e para o aceito em outro Mac da pessoa, que o motor adota sozinho, e não se repete quando o mural já existe.
    /// - Returns: `false` se já existe pacote com esse `id`, sem tocar nele.
    @MainActor
    func adoptBoard(_ id: BoardID, cloud: BoardCloudInfo, name: String?) async throws -> Bool {
        guard try await registry.library.createBoard(id: id, name: name ?? Self.provisionalName, cloud: cloud) != nil else {
            return false
        }
        if cloud.database == .shared { didAdoptSharedBoard(id) }
        delivery.tabs?.libraryDidChange()
        return true
    }

    // MARK: Mural removido

    /// O mural deixou de existir no iCloud para este Mac. Cada mudança no mural passa pela fila serial das entregas (o pacote que
    /// sai, em `serially`; o `cloud` que sai, em `withSession`), para não correr junto com uma junção ou uma colagem no mesmo
    /// mural. A leitura do manifesto, que só decide o que fazer, fica fora dela: `withSession` já usa a fila, e entrar nela de
    /// dentro dela travaria.
    ///
    /// O coordenador já parou de acompanhar o mural e apagou o estado dele antes de chamar (`remove`), e chama dentro da sua trava
    /// de eventos: pedir `stopTracking` daqui esperaria essa trava e travaria os dois. Por isso não há `stopTracking` aqui.
    @MainActor
    func boardRemoved(_ id: BoardID, reason: BoardRemovalReason) async {
        await handleRemoval(of: id, reason: reason)
    }

    /// O banco vem do manifesto; sem ele (mural ilegível ou já sem `cloud`), vale o banco do coordenador que avisou.
    ///
    /// - Mural de outra pessoa (banco compartilhado), ou do banco privado com `.zoneDeleted` (ela o apagou ou parou de
    ///   compartilhá-lo em outro Mac): o pacote sai, pelo caminho de "Apagar Mural" (vai para o Lixo, e a aba fecha).
    /// - Banco privado com `.accountChanged`, `.cloudDataErased` ou `.accessRevoked`: só a cópia na nuvem sumiu. O pacote fica e o
    ///   mural volta a ser só deste Mac; apagá-lo perderia o conteúdo da pessoa.
    private func handleRemoval(of id: BoardID, reason: BoardRemovalReason) async {
        let route = BoardRoute.saved(id)
        let snapshot = try? await registry.library.open(route)
        let database = snapshot?.manifest.cloud?.database ?? BoardCloudInfo.Database(rawValue: scope.rawValue) ?? .private
        let name =
            snapshot?.manifest.name
            ?? String(
                localized: "Mural",
                comment: "Nome de reserva de um mural quando o nome dele não pôde ser lido; «mural» é o quadro de cartões")
        if database == .private, reason != .zoneDeleted {
            await keepLocally(id, name: name)
        } else {
            await delivery.serially { [self] in await removePackage(id, name: name, database: database) }
        }
    }

    /// Fecha a aba (se aberta) e manda o pacote para o Lixo, como a exclusão feita pela pessoa.
    private func removePackage(_ id: BoardID, name: String, database: BoardCloudInfo.Database) async {
        let route = BoardRoute.saved(id)
        do {
            if let tabs = delivery.tabs {
                try await tabs.deleteBoard(route)
            } else {
                await registry.close(id)
                try await registry.library.deleteBoard(route)
            }
        } catch BoardLibraryError.unavailableRoute {
            // Já não há pacote neste Mac: não há o que apagar nem o que avisar.
            return
        } catch {
            Self.log.error("Mural removido não apagado: \(String(describing: error), privacy: .public)")
            notify(
                CloudSyncNotice(
                    boardID: id,
                    message: String(
                        localized: "O mural “\(name)” deixou de existir no iCloud, mas não pôde ser removido deste Mac.",
                        comment: "Aviso de iCloud: o valor é o nome do mural"))
            )
            return
        }
        let message =
            database == .shared
            ? String(
                localized: "Você não tem mais acesso ao mural “\(name)”. Ele foi movido para o Lixo.",
                comment: "Aviso de iCloud: quem compartilhou tirou o acesso; o valor é o nome do mural; «Lixo» é a Lixeira do macOS")
            : String(
                localized: "O mural “\(name)” foi apagado do iCloud em outro Mac. Ele foi movido para o Lixo.",
                comment: "Aviso de iCloud: o valor é o nome do mural; «Lixo» é a Lixeira do macOS")
        notify(CloudSyncNotice(boardID: id, message: message))
    }

    /// Tira o `cloud` do manifesto e avisa a pessoa. Com uma janela do mural aberta (aba, aba fechando ou sessão avulsa), pela
    /// própria sessão (`setCloud`, que também desliga o modo só leitura): gravar pela biblioteca por baixo dela faria a próxima
    /// gravação da sessão devolver o `cloud` ao disco. Sem janela, pela biblioteca.
    private func keepLocally(_ id: BoardID, name: String) async {
        let route = BoardRoute.saved(id)
        do {
            if openSessions.live.contains(where: { $0.boardID == id && !$0.isClosed }) {
                try await delivery.withSession(for: route) { session, _ in try await session.setCloud(nil) }
            } else {
                guard try await clearCloudOnDisk(id) else { return }
            }
            notify(
                CloudSyncNotice(
                    boardID: id,
                    message: String(
                        localized: "O mural “\(name)” voltou a ser só deste Mac: a cópia dele no iCloud não está mais disponível.",
                        comment: "Aviso de iCloud: o valor é o nome do mural")))
        } catch {
            Self.log.error("Mural não voltou a ser local: \(String(describing: error), privacy: .public)")
            notify(
                CloudSyncNotice(
                    boardID: id,
                    message: String(
                        localized: "O mural “\(name)” perdeu a cópia no iCloud, mas continua marcado como sincronizado.",
                        comment: "Aviso de iCloud: o valor é o nome do mural")))
        }
    }

    /// Tira o `cloud` do manifesto pela biblioteca, para o mural sem janela. Se uma gravação de outra janela passar na frente
    /// (revisão velha), lê de novo e tenta uma vez mais.
    /// - Returns: `false` se o mural já não existe.
    private func clearCloudOnDisk(_ id: BoardID) async throws -> Bool {
        let route = BoardRoute.saved(id)
        for attempt in 1...2 {
            do {
                guard var snapshot = try await registry.library.open(route) else { return false }
                if snapshot.manifest.cloud != nil {
                    snapshot.manifest.cloud = nil
                    try await registry.library.repository(for: route).save(snapshot)
                }
                return true
            } catch BoardRepositoryError.staleRevision where attempt == 1 {
                continue
            }
        }
        return false
    }
}
