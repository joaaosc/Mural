import CoreGraphics
import Foundation
import ImageIO
import MuralKit
import Observation
import os

/// Um mural aberto numa janela: o modelo vivo, que pode ter mudanças ainda não gravadas.
struct LiveBoard {
    let id: BoardID
    let model: BoardModel
    /// O tema próprio do mural na janela (`rawValue` da paleta); `nil` segue o padrão do app.
    var themePalette: String? = nil
}

/// Quem pede capas. Cada um tem o próprio pedido; o serviço atende a união deles, e um pedido novo de um deles
/// substitui só o dele.
enum CoverRequester: Hashable {
    case sidebar
    case gallery
    case panel
    case pasteGallery
    case boardPicker
    /// Pedidos sem identificação: dividem um único pedido entre si.
    case other
}

/// Mantém prontas as capas dos murais para a vitrine.
///
/// A capa de um mural fechado vem do disco (`BoardCoverFiles`) quando a revisão confere; senão é desenhada a partir
/// do mural salvo, gravada com a revisão e mostrada. A capa de um mural aberto numa janela é desenhada do modelo
/// vivo, que pode ter mudanças ainda não gravadas, e por isso não vai para o disco: a revisão em disco não
/// corresponde a ele.
///
/// A capa é desenhada no tema do próprio mural (o dele ou, sem tema, o padrão do app) e só vale enquanto o tema confere:
/// o nome da paleta vai na chave da capa, na memória e no arquivo (variante do nome). No tema próprio da pessoa o nome
/// leva também a marca da receita gravada (`ThemeStore.customCoverMark`), senão a capa antiga continuaria valendo depois
/// de as cores mudarem. Mudar o tema de um mural aberto, o padrão do app ou a receita do tema próprio refaz as capas
/// afetadas na mesma fila.
///
/// O trabalho corre numa fila serial, uma capa por vez. Cada desenho ocupa a thread principal só durante o
/// `ImageRenderer`; ler, decodificar, codificar e apagar arquivos acontece fora dela.
@MainActor
@Observable
final class BoardCoverService {
    /// A capa de cada mural que está na memória; a vitrine observa.
    @ObservationIgnored private var storage: [BoardID: CGImage] = [:]
    var images: [BoardID: CGImage] {
        access(keyPath: \.images)
        return storage
    }

    /// Uma célula acompanha apenas o seu mural. A vitrine que pede todas as capas acompanha o conjunto.
    private(set) subscript(id: BoardID) -> CGImage? {
        get {
            access(keyPath: \.[id])
            return storage[id]
        }
        set {
            withMutation(keyPath: \.[id]) {
                withMutation(keyPath: \.images) { storage[id] = newValue }
            }
        }
    }

    private static let log = Logger(subsystem: "com.joaocosta.Mural", category: "Capas")

    /// O que a imagem na memória representa.
    private struct Shown {
        /// A revisão do conteúdo, em disco, de que a imagem vem; `nil` quando foi desenhada de um mural vivo.
        var revision: Int?
        /// De que modelo vivo, e em que revisão dele, a imagem foi desenhada, para só redesenhar se ele mudou; `nil` quando veio do disco.
        var live: LiveDrawing?
        /// A variante do tema com que a imagem foi desenhada (`coverVariant(of:)`); `nil` quando é desconhecida (capa
        /// antiga, gravada antes das variantes), o que a faz valer como desatualizada em qualquer tema.
        var variant: String?
        /// O tema próprio do mural na hora do desenho; `nil` quando seguia o padrão (então uma mudança do padrão a refaz).
        var ownPalette: ThemePalette?
        /// Ordem de uso: quanto maior, mais recente.
        var lastUse: Int

        /// A imagem já mostra o conteúdo atual deste modelo.
        func isDrawn(from model: BoardModel) -> Bool {
            live?.model === model && live?.revision == model.boardRevision
        }
    }

    /// O mural vivo de que uma imagem foi desenhada. `BoardModel.boardRevision` conta as mudanças em O(1), sem comparar o `Board`
    /// inteiro; ele recomeça do zero num modelo novo do mesmo mural, por isso a referência (fraca) também entra na comparação.
    private struct LiveDrawing {
        weak var model: BoardModel?
        let revision: UInt64
    }

    /// A capa mais recente que o disco tem, já decodificada.
    private nonisolated struct StoredCover: Sendable {
        let revision: Int
        /// A paleta com que foi desenhada (a variante do arquivo).
        let variant: String?
        let image: CGImage
    }

    private let library: BoardLibrary
    private let files: BoardCoverFiles
    private let liveBoards: @MainActor () -> [LiveBoard]
    private let linkPreviewFiles: @MainActor (BoardID) -> LinkPreviewFiles?
    private let render: @MainActor (Board, BoardModel, LinkPreviewFiles?, ThemePalette) async -> CGImage?
    private let defaultPalette: @MainActor () -> ThemePalette
    private let customCoverMark: @MainActor () -> String
    private let memoryLimit: Int
    private let memoryByteLimit: Int
    /// Quanto o mural aberto precisa ficar sem mudar para a capa dele ser redesenhada (o desenho ocupa a thread principal).
    private let liveRedrawDelay: Duration

    @ObservationIgnored private var memory: [BoardID: Shown] = [:]
    @ObservationIgnored private var clock = 0
    /// Os murais dos pedidos, na ordem de prioridade, menos os que já foram atendidos.
    @ObservationIgnored private var pending: [BoardLibraryEntry] = []
    /// O pedido vivo de cada requisitante.
    @ObservationIgnored private var requests: [CoverRequester: [BoardLibraryEntry]] = [:]
    /// A união dos pedidos vivos: o que o serviço mantém pronto e protege do descarte da memória.
    private var requestedIDs: Set<BoardID> {
        requests.values.reduce(into: Set<BoardID>()) { ids, entries in ids.formUnion(entries.map(\.manifest.id)) }
    }
    /// Os murais dos pedidos, para refazer a capa de um deles quando o tema muda sem novo pedido.
    @ObservationIgnored private var knownEntries: [BoardID: BoardLibraryEntry] = [:]
    @ObservationIgnored private var themeObservation: ObservationTracking.Token?
    @ObservationIgnored private var memoryPressure: (any DispatchSourceMemoryPressure)?
    @ObservationIgnored private var isDrainScheduled = false
    /// Os redesenhos que esperam a pausa nas mudanças, um por mural aberto: cada mudança nova refaz a espera.
    @ObservationIgnored private var liveRedraws: [BoardID: Task<Void, Never>] = [:]
    /// Fim da fila serial: o último trabalho entregue, que o próximo espera terminar.
    @ObservationIgnored private var lane: Task<Void, Never>?
    @ObservationIgnored private var outstandingJobs = 0
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    isolated deinit {
        memoryPressure?.cancel()
        for task in liveRedraws.values { task.cancel() }
        lane?.cancel()
    }

    /// - Parameters:
    ///   - library: de onde vem o conteúdo dos murais fechados.
    ///   - files: a pasta das capas gravadas.
    ///   - liveBoards: os murais abertos em janelas agora; consultada a cada capa.
    ///   - linkPreviewFiles: a pasta das prévias dos links e das capas de música de um mural.
    ///   - defaultPalette: a paleta padrão do app, a das capas de murais sem tema próprio; é observada, e mudar refaz
    ///     essas capas.
    ///   - customCoverMark: a marca da receita gravada do tema próprio, a das capas desse tema; é observada, e mudar refaz
    ///     as capas dos murais que usam o tema próprio.
    ///   - render: quem desenha a capa; os testes trocam por um que conta as chamadas.
    ///   - memoryLimit: quantas imagens ficam na memória; passando disso, saem as menos recentes que nenhum pedido vivo
    ///     inclui (a união dos pedidos de todos os requisitantes nunca é descartada, mesmo acima do limite).
    ///   - memoryByteLimit: quantos bytes de pixels as imagens fora de qualquer pedido podem somar; vale junto com `memoryLimit`.
    ///   - liveRedrawDelay: a pausa nas mudanças de um mural aberto, com capa já à mostra, antes de a capa ser redesenhada; os
    ///     testes encurtam.
    init(
        library: BoardLibrary,
        files: BoardCoverFiles,
        liveBoards: @escaping @MainActor () -> [LiveBoard],
        linkPreviewFiles: @escaping @MainActor (BoardID) -> LinkPreviewFiles?,
        defaultPalette: @escaping @MainActor () -> ThemePalette = { ThemeStore.shared.defaultPalette },
        customCoverMark: @escaping @MainActor () -> String = { ThemeStore.shared.customCoverMark },
        render: @escaping @MainActor (Board, BoardModel, LinkPreviewFiles?, ThemePalette) async -> CGImage? = {
            await BoardCoverRenderer.render(board: $0, model: $1, linkPreviewFiles: $2, palette: $3)
        },
        memoryLimit: Int = 30,
        memoryByteLimit: Int = 48 * 1024 * 1024,
        liveRedrawDelay: Duration = .seconds(2)
    ) {
        self.library = library
        self.files = files
        self.liveBoards = liveBoards
        self.linkPreviewFiles = linkPreviewFiles
        self.defaultPalette = defaultPalette
        self.customCoverMark = customCoverMark
        self.render = render
        self.memoryLimit = memoryLimit
        self.memoryByteLimit = memoryByteLimit
        self.liveRedrawDelay = liveRedrawDelay
    }

    // MARK: Pedidos

    /// Pede as capas de `entries`. A ordem é a prioridade: a primeira é a mais urgente (a do centro da vitrine).
    /// Um pedido novo de `requester` substitui só o pedido anterior dele: o que esperava na fila por causa dele sai, e o
    /// que outros requisitantes pediram continua. A capa que já está sendo feita termina.
    func request(_ entries: [BoardLibraryEntry], from requester: CoverRequester = .other) {
        var seen = Set<BoardID>()
        let mine = entries.filter { seen.insert($0.manifest.id).inserted }
        requests[requester] = mine.isEmpty ? nil : mine
        // Fica na fila o que outro requisitante ainda pede e este não repetiu.
        let wanted = requestedIDs
        pending = mine + pending.filter { !seen.contains($0.manifest.id) && wanted.contains($0.manifest.id) }
        for entry in entries { knownEntries[entry.manifest.id] = entry }
        observeThemesIfNeeded()
        observeMemoryPressureIfNeeded()
        for id in seen { touch(id) }
        trimMemory()
        if !pending.isEmpty { scheduleDrain() }
    }

    /// Espera a fila esvaziar: pedidos, atualizações e limpezas, inclusive os que chegarem enquanto espera.
    func waitUntilIdle() async {
        guard outstandingJobs > 0 else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    /// Faz a capa de `board` de novo depois de um envio: desenha, grava com a revisão dada e mostra. Não lê o disco
    /// e entra na fila serial, atrás do que já está em andamento.
    /// - Parameter themePalette: o tema próprio do mural (`rawValue`); `nil` ou desconhecido segue o padrão do app.
    func refresh(board: Board, model: BoardModel, boardID: BoardID, revision: Int, themePalette: String?) async {
        let own = themePalette.flatMap(ThemePalette.init(rawValue:))
        let job = enqueue { [self] in
            await drawAndShow(board: board, model: model, boardID: boardID, revision: revision, ownPalette: own)
        }
        await job.value
    }

    /// Apaga as capas dos murais que não estão em `boardIDs`: da memória e do pedido na hora, do disco na fila, atrás do
    /// que já está em andamento.
    func sweep(keeping boardIDs: Set<BoardID>) {
        pending.removeAll { !boardIDs.contains($0.manifest.id) }
        for (requester, entries) in requests {
            let kept = entries.filter { boardIDs.contains($0.manifest.id) }
            requests[requester] = kept.isEmpty ? nil : kept
        }
        knownEntries = knownEntries.filter { boardIDs.contains($0.key) }
        for id in Array(images.keys) where !boardIDs.contains(id) { forget(id) }
        enqueue { [files] in await Self.sweepCovers(files: files, keeping: boardIDs) }
    }

    // MARK: Fila serial

    /// Coloca um trabalho no fim da fila: ele começa quando o anterior termina.
    @discardableResult
    private func enqueue(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = lane
        outstandingJobs += 1
        let task = Task { @MainActor [self] in
            await previous?.value
            await work()
            jobFinished()
        }
        lane = task
        return task
    }

    private func jobFinished() {
        outstandingJobs -= 1
        guard outstandingJobs == 0 else { return }
        lane = nil
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Uma capa por trabalho: o que chegar à fila entre uma capa e outra (uma atualização, uma limpeza) passa na frente
    /// da próxima do pedido.
    private func scheduleDrain() {
        guard !isDrainScheduled else { return }
        isDrainScheduled = true
        enqueue { [self] in await drainNext() }
    }

    private func drainNext() async {
        isDrainScheduled = false
        guard !pending.isEmpty else { return }
        let entry = pending.removeFirst()
        await process(entry)
        guard !pending.isEmpty else { return }
        // Cada capa é desenhada de uma vez na linha principal. Com outras na fila (trocar o tema padrão refaz todas as pedidas),
        // um quadro de folga entre uma e outra deixa a janela desenhar e atender a pessoa, em vez de travar até a última.
        defer { if !pending.isEmpty { scheduleDrain() } }
        do { try await Task.sleep(for: Self.breathBetweenCovers) } catch { return }
    }

    private static let breathBetweenCovers: Duration = .milliseconds(16)

    // MARK: Tema

    /// Fica de olho no padrão do app, na receita do tema próprio e no tema próprio dos murais abertos; quando algum muda,
    /// refaz as capas afetadas.
    private func observeThemesIfNeeded() {
        guard themeObservation == nil else { return }
        themeObservation = withContinuousObservation(options: .didSet) { [weak self] event in
            guard let self else { return }
            _ = defaultPalette()
            _ = customCoverMark()
            _ = liveBoards()
            if event.kind == .didSet {
                Task { @MainActor [weak self] in self?.themesChanged() }
            }
        }
    }

    /// A paleta que a capa de `id` deve ter agora: a do mural aberto, ou a guardada com a imagem (mural fechado), ou o padrão.
    private func wantedPalette(for id: BoardID, shown: Shown, live: [BoardID: LiveBoard]) -> ThemePalette {
        let own = live[id].map { $0.themePalette.flatMap(ThemePalette.init(rawValue:)) } ?? shown.ownPalette
        return own ?? defaultPalette()
    }

    /// O que a capa de uma paleta leva no nome do arquivo e na memória: o nome da paleta e, no tema próprio, a marca da
    /// receita gravada (só letras, como a variante exige).
    private func coverVariant(of palette: ThemePalette) -> String {
        palette == .custom ? palette.rawValue + customCoverMark() : palette.rawValue
    }

    private func liveByID() -> [BoardID: LiveBoard] {
        Dictionary(liveBoards().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Põe à frente da fila os murais pedidos cuja capa tem tema diferente do de agora. Os que ninguém pede ficam como
    /// estão: quem pedir depois confere o tema em `loadOrDraw`.
    private func themesChanged() {
        let live = liveByID()
        var stale: [BoardLibraryEntry] = []
        for id in requestedIDs {
            guard images[id] != nil, let shown = memory[id], let entry = knownEntries[id] else { continue }
            if coverVariant(of: wantedPalette(for: id, shown: shown, live: live)) != shown.variant { stale.append(entry) }
        }
        enqueueStale(stale)
    }

    private func enqueueStale(_ stale: [BoardLibraryEntry]) {
        guard !stale.isEmpty else { return }
        let ids = Set(stale.map(\.manifest.id))
        pending = stale + pending.filter { !ids.contains($0.manifest.id) }
        scheduleDrain()
    }

    /// O tema pode ter mudado enquanto a capa era desenhada (a paleta foi lida antes do `await`): se a imagem mostrada
    /// não tem o tema de agora, a capa entra de novo na fila.
    private func requeueIfThemeChanged(_ id: BoardID) {
        guard requestedIDs.contains(id), let shown = memory[id], let entry = knownEntries[id] else { return }
        if coverVariant(of: wantedPalette(for: id, shown: shown, live: liveByID())) != shown.variant {
            enqueueStale([entry])
        }
    }

    // MARK: Uma capa

    private func process(_ entry: BoardLibraryEntry) async {
        if let live = liveBoards().first(where: { $0.id == entry.manifest.id }) {
            await drawLive(live)
        } else {
            await loadOrDraw(entry)
        }
    }

    /// Mural aberto: desenha do modelo vivo, só se o conteúdo ou o tema mudou desde a última capa (ou se não há imagem).
    /// Não grava.
    ///
    /// O conteúdo se compara pela revisão do modelo (O(1)). Mudou só o conteúdo e já há capa à mostra: ela serve por enquanto, e o
    /// redesenho (síncrono na thread principal, com até 120 cartões) espera o mural ficar `liveRedrawDelay` sem mudar, em vez de
    /// rodar no meio da edição. Sem imagem ou com o tema trocado, desenha já.
    private func drawLive(_ live: LiveBoard, defersChanges: Bool = true) async {
        let own = live.themePalette.flatMap(ThemePalette.init(rawValue:))
        let palette = own ?? defaultPalette()
        let variant = coverVariant(of: palette)
        if images[live.id] != nil, let shown = memory[live.id], shown.variant == variant {
            touch(live.id)
            if shown.isDrawn(from: live.model) { return }
            if defersChanges {
                scheduleLiveRedraw(of: live.id, revision: live.model.boardRevision)
                return
            }
        }
        let board = live.model.board
        let revision = live.model.boardRevision
        guard let image = await render(board, live.model, linkPreviewFiles(live.id), palette) else {
            Self.log.error("A capa do mural aberto \(live.id.description, privacy: .public) não foi desenhada")
            return
        }
        show(
            image, for: live.id, revision: nil, live: LiveDrawing(model: live.model, revision: revision), variant: variant,
            ownPalette: own)
        requeueIfThemeChanged(live.id)
    }

    /// Espera o mural aberto ficar `liveRedrawDelay` sem mudar e então põe o redesenho da capa na fila. Um pedido novo do mesmo mural
    /// refaz a espera, e uma mudança durante ela também (a revisão é conferida ao fim de cada espera).
    private func scheduleLiveRedraw(of id: BoardID, revision: UInt64) {
        liveRedraws[id]?.cancel()
        liveRedraws[id] = Task { [weak self, delay = liveRedrawDelay] in
            var seen = revision
            while true {
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled, let self, let live = liveBoards().first(where: { $0.id == id }) else { return }
                if live.model.boardRevision != seen {
                    seen = live.model.boardRevision
                    continue
                }
                liveRedraws[id] = nil
                enqueue { [self] in await drawLive(live, defersChanges: false) }
                return
            }
        }
    }

    /// Mural fechado: usa a imagem da memória ou a capa do disco se a revisão e o tema conferem; senão desenha de novo.
    private func loadOrDraw(_ entry: BoardLibraryEntry) async {
        let id = entry.manifest.id
        // O pedido pode ser mais velho que a imagem mostrada (um `refresh` depois dele): vale a revisão mais nova.
        let revision = max(entry.manifest.contentRevision, memory[id]?.revision ?? 0)

        // Uma imagem dessa revisão serve, desde que o tema também confira
        // (o próprio, guardado com a imagem, ou o padrão de agora).
        if let shown = memory[id], let known = shown.revision, known >= revision, images[id] != nil,
            shown.variant == coverVariant(of: shown.ownPalette ?? defaultPalette())
        {
            touch(id)
            return
        }

        // O tema de um mural fechado está no view-state dele; lido sem abrir o mural.
        let own = await library.readThemePalette(entry.route).flatMap(ThemePalette.init(rawValue:))
        let variant = coverVariant(of: own ?? defaultPalette())

        let stored = await Self.readStoredCover(files: files, boardID: id)
        if let stored, stored.revision == revision, stored.variant == variant {
            show(stored.image, for: id, revision: revision, variant: variant, ownPalette: own)
            return
        }
        // Só há capa velha (de outra revisão ou outro tema): aparece já, no lugar do vazio, enquanto a nova é desenhada.
        if let stored, images[id] == nil {
            show(stored.image, for: id, revision: stored.revision, variant: stored.variant, ownPalette: own)
        }

        guard let (board, package) = await readBoard(of: entry) else { return }
        let model = BoardModel(board: board, store: BoardStore(directory: package), persistence: .deferred)
        await drawAndShow(board: board, model: model, boardID: id, revision: revision, ownPalette: own)
    }

    /// O conteúdo salvo do mural e o pacote onde ele está. Falha de leitura é registrada e deixa o mural sem capa nova.
    private func readBoard(of entry: BoardLibraryEntry) async -> (Board, URL)? {
        let id = entry.manifest.id
        do {
            guard let board = try await library.readBoard(entry.route) else {
                Self.log.error("O mural \(id.description, privacy: .public) não tem conteúdo para a capa")
                return nil
            }
            let repository = try await library.repository(for: entry.route)
            return (board, await repository.packageURL(for: id))
        } catch {
            Self.log.error(
                "Não foi possível ler o mural \(id.description, privacy: .public): \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    /// Desenha, grava com a revisão (fora da thread principal) e mostra.
    private func drawAndShow(
        board: Board, model: BoardModel, boardID: BoardID, revision: Int, ownPalette: ThemePalette?
    ) async {
        let palette = ownPalette ?? defaultPalette()
        // A variante é lida antes do desenho: se o tema mudar enquanto a capa é feita, ela fica com a variante antiga e
        // `requeueIfThemeChanged` a refaz.
        let variant = coverVariant(of: palette)
        guard let image = await render(board, model, linkPreviewFiles(boardID), palette) else {
            Self.log.error("A capa do mural \(boardID.description, privacy: .public) não foi desenhada")
            return
        }
        do {
            try await Self.storeCover(image, files: files, boardID: boardID, revision: revision, variant: variant)
        } catch {
            Self.log.error(
                "Não foi possível gravar a capa de \(boardID.description, privacy: .public): \(error.localizedDescription, privacy: .private)"
            )
        }
        // A imagem vale mesmo que a gravação tenha falhado: só a próxima abertura do app a desenha de novo.
        show(image, for: boardID, revision: revision, variant: variant, ownPalette: ownPalette)
        requeueIfThemeChanged(boardID)
    }

    // MARK: Memória

    private func show(
        _ image: CGImage, for id: BoardID, revision: Int?, live: LiveDrawing? = nil, variant: String?,
        ownPalette: ThemePalette?
    ) {
        self[id] = image
        memory[id] = Shown(
            revision: revision, live: live, variant: variant, ownPalette: ownPalette, lastUse: nextTick())
        trimMemory()
    }

    private func touch(_ id: BoardID) {
        guard memory[id] != nil else { return }
        memory[id]?.lastUse = nextTick()
    }

    private func nextTick() -> Int {
        clock += 1
        return clock
    }

    private func forget(_ id: BoardID) {
        self[id] = nil
        memory[id] = nil
    }

    /// Os bytes de pixels de uma imagem na memória.
    nonisolated static func byteCount(of image: CGImage) -> Int { image.bytesPerRow * image.height }

    /// Passando de `memoryLimit` imagens ou de `memoryByteLimit` bytes, descarta as menos recentes que nenhum pedido vivo inclui.
    private func trimMemory() {
        var bytes = images.values.reduce(0) { $0 + Self.byteCount(of: $1) }
        guard images.count > memoryLimit || bytes > memoryByteLimit else { return }
        let requested = requestedIDs
        let leastRecentFirst = images.keys
            .filter { !requested.contains($0) }
            .sorted { (memory[$0]?.lastUse ?? 0) < (memory[$1]?.lastUse ?? 0) }
        for id in leastRecentFirst where images.count > memoryLimit || bytes > memoryByteLimit {
            bytes -= images[id].map(Self.byteCount(of:)) ?? 0
            forget(id)
        }
    }

    /// Solta todas as imagens que nenhum pedido vivo inclui (o que não está na tela); as pedidas ficam.
    func releaseUnrequested() {
        let requested = requestedIDs
        for id in Array(images.keys) where !requested.contains(id) { forget(id) }
    }

    /// Com o sistema pedindo memória (aviso ou crítico), solta o que ninguém está vendo. A fonte vive tanto quanto o serviço.
    private func observeMemoryPressureIfNeeded() {
        guard memoryPressure == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.releaseUnrequested() }
        }
        source.resume()
        memoryPressure = source
    }

    // MARK: Disco, fora da thread principal

    /// A capa mais recente do mural no disco, decodificada na hora para a vitrine não decodificar ao desenhar.
    @concurrent
    private nonisolated static func readStoredCover(files: BoardCoverFiles, boardID: BoardID) async -> StoredCover? {
        guard let cover = files.latest(for: boardID),
            let image = decodeCover(at: cover.url, maxPixelSize: coverMaxPixelSize)
        else { return nil }
        return StoredCover(revision: cover.revision, variant: cover.variant, image: image)
    }

    @concurrent
    private nonisolated static func storeCover(
        _ image: CGImage, files: BoardCoverFiles, boardID: BoardID, revision: Int, variant: String
    ) async throws {
        try files.store(image, for: boardID, revision: revision, variant: variant)
    }

    @concurrent
    private nonisolated static func sweepCovers(files: BoardCoverFiles, keeping boardIDs: Set<BoardID>) async {
        files.sweep(keeping: boardIDs)
    }
}

/// O lado maior, em pixels, com que uma capa do disco é decodificada: o tamanho com que o desenho a grava
/// (320 pt de `BoardCoverView.size` na escala 2 do `BoardCoverRenderer`; um teste confere a conta). Um arquivo maior que isso (corrompido, de outra versão) não
/// ocupa mais memória do que uma capa normal.
nonisolated let coverMaxPixelSize = 640

/// Decodifica a imagem do arquivo sem passar de `maxPixelSize` no lado maior (ImageIO), já pronta para desenhar. Devolve
/// `nil` se o arquivo não é uma imagem legível.
nonisolated func decodeCover(at url: URL, maxPixelSize: Int) -> CGImage? {
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}
