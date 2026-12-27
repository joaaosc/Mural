import AppKit
import CoreLocation
import Foundation
import MuralKit
import OSLog
import Observation

/// Busca e guarda a previsão em memória. A coordenada é arredondada a 0,01° (cerca de 1 km): lugares próximos dividem o cache.
/// A previsão vale até `expires`; pedidos iguais em voo viram um só; depois de uma falha, a mesma coordenada espera 10 s.
/// A renovação de um lugar à vista, sem previsão, espera 1 min e dobra a cada falha seguida, até 15 min.
@MainActor
@Observable
final class WeatherCenter {
    /// Só o texto do erro entra no log: a coordenada do lugar é dado da pessoa e fica de fora.
    nonisolated private static let log = Logger(subsystem: "com.joaocosta.Mural", category: "Tempo")
    #if DEBUG
    static let shared = WeatherCenter(
        provider: LaunchConfiguration.isUITesting ? FakeWeather() : WeatherKitService(),
        loadImage: LaunchConfiguration.isUITesting ? { @Sendable _ in FakeWeather.fixturePNG } : WeatherCenter.downloadImage)
    #else
    static let shared = WeatherCenter(provider: WeatherKitService(), loadImage: WeatherCenter.downloadImage)
    #endif

    struct Key: Hashable {
        var latitude: Int
        var longitude: Int

        init(_ place: PlaceInfo) {
            latitude = Int((place.latitude * 100).rounded())
            longitude = Int((place.longitude * 100).rounded())
        }
    }

    static let failureBackoff: TimeInterval = 10

    /// Contador de UM lugar: sobe a cada previsão nova ou falha desse lugar, e só quem leu `cached` ou `failed` dele é
    /// reavaliado (um contador global refazia todos os cartões do Tempo a cada previsão, de qualquer lugar).
    @Observable
    final class PlaceRevision {
        fileprivate(set) var value = 0
        /// Pedidos de "Atualizar" do lugar: reabre a busca só dos cartões dele.
        fileprivate(set) var refreshes = 0
    }

    /// Quantas vezes a pessoa pediu "Atualizar" para este lugar (ou para todos); só os cartões do lugar a releem.
    func refreshCount(for place: PlaceInfo?) -> Int {
        guard let place, place.hasValidCoordinates else { return 0 }
        return revision(for: Key(place)).refreshes
    }
    private nonisolated enum FetchOutcome: Sendable {
        case loaded(WeatherCardData)
        /// A previsão veio, mas a marca da Apple não: guardada sem aparecer, para a próxima tentativa pedir só a imagem.
        case missingMark(WeatherCardData)
        case failed
        case cancelled
    }

    @ObservationIgnored private let provider: any WeatherProviding
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let loadImage: @Sendable (URL) async -> Data?
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void
    @ObservationIgnored private var entries: [Key: WeatherCardData] = [:]
    /// Previsões que esperam a marca da Apple; nunca são mostradas daqui.
    @ObservationIgnored private var awaitingMark: [Key: WeatherCardData] = [:]
    @ObservationIgnored private var expiration: Task<Void, Never>?
    @ObservationIgnored private var nextExpiration: Date?
    @ObservationIgnored private var failures: [Key: Date] = [:]
    @ObservationIgnored private var inFlight: [Key: Task<FetchOutcome, Never>] = [:]
    @ObservationIgnored private var generations: [Key: Int] = [:]
    @ObservationIgnored private var revisions: [Key: PlaceRevision] = [:]
    /// Quantos cartões na tela querem a previsão de cada lugar; a renovação do lugar só existe enquanto houver algum.
    @ObservationIgnored private var watchers: [Key: Int] = [:]
    @ObservationIgnored private var renewals: [Key: Task<Void, Never>] = [:]
    @ObservationIgnored private var images: [URL: NSImage] = [:]
    @ObservationIgnored private var imageTasks: [URL: Task<NSImage?, Never>] = [:]
    @ObservationIgnored private var imageFailures: [URL: Date] = [:]

    init(
        provider: any WeatherProviding, now: @escaping () -> Date = { .now },
        loadImage: @escaping @Sendable (URL) async -> Data? = { _ in nil },
        sleep: @escaping @Sendable (Duration) async -> Void = {
            do { try await Task.sleep(for: $0) } catch { return }
        }
    ) {
        self.provider = provider
        self.now = now
        self.loadImage = loadImage
        self.sleep = sleep
    }

    private func revision(for key: Key) -> PlaceRevision {
        if let revision = revisions[key] { return revision }
        let revision = PlaceRevision()
        revisions[key] = revision
        return revision
    }

    isolated deinit {
        expiration?.cancel()
        for task in renewals.values { task.cancel() }
        for task in inFlight.values { task.cancel() }
        for task in imageTasks.values { task.cancel() }
    }

    #if DEBUG
    var cachedForecastCount: Int { entries.count }
    var awaitingMarkCount: Int { awaitingMark.count }
    #endif

    // Um único prazo para o cache inteiro, mesmo sem cartões na tela. Limpar não renova a previsão.
    private func scheduleExpiration() {
        let deadline = [entries, awaitingMark].flatMap(\.values).map(\.expires).min()
        guard nextExpiration != deadline else { return }
        expiration?.cancel()
        expiration = nil
        nextExpiration = deadline
        guard let deadline else { return }
        let delay = min(86_400, max(0, deadline.timeIntervalSince(now())))
        expiration = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.nextExpiration = nil
            let date = self.now()
            for (key, data) in self.entries where data.expires <= date {
                self.entries[key] = nil
                self.revision(for: key).value += 1
            }
            self.awaitingMark = self.awaitingMark.filter { $0.value.expires > date }
            self.scheduleExpiration()
        }
    }

    private func usable(_ data: WeatherCardData) -> Bool {
        data.expires > now() && data.attribution.httpsLegalURL != nil
    }

    /// A previsão guardada e ainda válida, sem rede. Só vale com a marca oficial da Apple já carregada em memória.
    func cached(for place: PlaceInfo) -> WeatherCardData? {
        guard place.hasValidCoordinates else { return nil }
        let key = Key(place)
        _ = revision(for: key).value
        guard let data = entries[key], data.expires > now(), images[data.attribution.markDarkURL] != nil else { return nil }
        return data
    }

    /// A marca já em memória, sem disparar rede.
    func cachedMark(at url: URL) -> NSImage? {
        images[url]
    }

    /// O link das fontes de dados da previsão DESTE lugar (a Apple exige a marca e o link junto da previsão), só https.
    func legalURL(for place: PlaceInfo?) -> URL? {
        place.flatMap { cached(for: $0)?.attribution.httpsLegalURL }
    }

    /// A última busca deste lugar falhou e ainda não houve sucesso depois.
    func failed(for place: PlaceInfo) -> Bool {
        guard place.hasValidCoordinates else { return false }
        let key = Key(place)
        _ = revision(for: key).value
        return failures[key] != nil
    }

    /// Esquece a falha e a previsão do lugar e avisa os cartões para buscar de novo (menu "Atualizar"). A falha da marca também:
    /// quem pede "Atualizar" quer a imagem agora, sem esperar os 60 s do recuo.
    func refresh(_ place: PlaceInfo?) {
        imageFailures.removeAll()
        if let place {
            guard place.hasValidCoordinates else { return }
            let key = Key(place)
            generations[key, default: 0] += 1
            inFlight.removeValue(forKey: key)?.cancel()
            failures[key] = nil
            entries[key] = nil
            awaitingMark[key] = nil
            scheduleExpiration()
            revision(for: key).value += 1
            revision(for: key).refreshes += 1
            // A renovação do lugar recomeça do zero: a contagem de falhas e o sono longo não valem mais depois do pedido da pessoa.
            if renewals.removeValue(forKey: key)?.cancel() != nil, watchers[key] != nil { startRenewal(place, key: key) }
        } else {
            for key in Set(inFlight.keys).union(revisions.keys) { generations[key, default: 0] += 1 }
            for task in inFlight.values { task.cancel() }
            inFlight.removeAll()
            failures.removeAll()
            entries.removeAll()
            awaitingMark.removeAll()
            scheduleExpiration()
            for revision in revisions.values {
                revision.value += 1
                revision.refreshes += 1
            }
        }
    }

    /// A previsão do lugar: do cache se vale; senão da rede. `nil` se não deu (e então não tenta de novo por 10 s). Um valor
    /// vencido nunca é devolvido: o cartão mostra o estado de falha em vez de uma previsão velha sem aviso.
    func forecast(for place: PlaceInfo) async -> WeatherCardData? {
        guard place.hasValidCoordinates else { return nil }
        if let data = cached(for: place) { return data }
        let key = Key(place)
        // A renovação pode acordar antes da tarefa de descarte.
        if entries.removeValue(forKey: key) != nil {
            scheduleExpiration()
            revision(for: key).value += 1
        }
        let generation = generations[key, default: 0]
        if let task = inFlight[key] {
            let outcome = await task.value
            guard generations[key, default: 0] == generation, case .loaded(let data) = outcome,
                usable(data)
            else { return nil }
            return data
        }
        if let failed = failures[key], now().timeIntervalSince(failed) < Self.failureBackoff { return nil }
        let provider = self.provider
        let held = awaitingMark.removeValue(forKey: key).flatMap { usable($0) ? $0 : nil }
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let task = Task { [weak self] () -> FetchOutcome in
            do {
                let data: WeatherCardData
                if let held { data = held } else { data = try await provider.forecast(for: location) }
                guard !Task.isCancelled, let self else { return .cancelled }
                // A Apple exige a marca gráfica oficial junto de qualquer dado meteorológico. Ela faz parte da mesma tarefa: quem
                // divide a busca também espera por ela, e ninguém recomeça a previsão enquanto a imagem baixa.
                guard self.usable(data) else { return .failed }
                guard await self.mark(at: data.attribution.markDarkURL) != nil else {
                    return Task.isCancelled ? .cancelled : .missingMark(data)
                }
                return Task.isCancelled ? .cancelled : .loaded(data)
            } catch {
                // Cancelar a busca (troca de lugar, janela fechada ou URLError cancelado) não é falha do serviço.
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    return .cancelled
                }
                let nsError = error as NSError
                Self.log.error(
                    "Previsão não obtida (domínio: \(nsError.domain, privacy: .public), código: \(nsError.code, privacy: .public)): \(error.localizedDescription, privacy: .private)"
                )
                return .failed
            }
        }
        inFlight[key] = task
        let outcome = await task.value
        // Atualizar invalida também o resultado atrasado, sem apagar a busca que o substituiu.
        guard generations[key, default: 0] == generation else { return nil }
        inFlight[key] = nil
        switch outcome {
        case .loaded(let data) where usable(data):
            entries[key] = data
            if data.expires < (nextExpiration ?? .distantFuture) { scheduleExpiration() }
            failures[key] = nil
            revision(for: key).value += 1
            return data
        case .loaded, .missingMark, .failed:
            if case .missingMark(let data) = outcome {
                awaitingMark[key] = data
                scheduleExpiration()
            }
            failures[key] = now()
            revision(for: key).value += 1
            return nil
        case .cancelled:
            return nil
        }
    }

    /// Um cartão do lugar entrou na tela: liga a renovação do lugar (uma só, não importa quantos cartões). Cada `watch` tem o seu
    /// `unwatch`.
    func watch(_ place: PlaceInfo) {
        guard place.hasValidCoordinates else { return }
        let key = Key(place)
        watchers[key, default: 0] += 1
        guard renewals[key] == nil else { return }
        startRenewal(place, key: key)
    }

    private func startRenewal(_ place: PlaceInfo, key: Key) {
        renewals[key] = Task { [weak self] in
            // Espera até a previsão vencer; sem sucesso, recua (1 min, dobrando a cada falha seguida, até 15 min).
            var failuresInARow = 0
            while !Task.isCancelled, let self {
                let data = await self.forecast(for: place)
                guard !Task.isCancelled else { return }
                failuresInARow = data == nil ? failuresInARow + 1 : 0
                await self.sleep(
                    .seconds(Self.renewalWait(expires: data?.expires, failuresInARow: failuresInARow, now: self.now())))
            }
        }
    }

    /// A espera até a próxima busca da renovação. Com previsão: até ela vencer (no mínimo 1 min, para não girar em falso). Sem
    /// previsão: 1 min, e o dobro a cada falha seguida, até 15 min; sem rede, um lugar na tela não pede uma previsão por minuto
    /// para sempre. "Atualizar" e a volta do cartão à tela recomeçam a renovação, e com ela a contagem.
    static func renewalWait(expires: Date?, failuresInARow: Int, now: Date) -> TimeInterval {
        if let expires { return max(60, expires.timeIntervalSince(now)) }
        return min(60 * pow(2, Double(max(0, failuresInARow - 1))), maximumRenewalWait)
    }
    static let maximumRenewalWait: TimeInterval = 15 * 60

    /// O cartão saiu da tela; quando o último do lugar sai, a renovação para.
    func unwatch(_ place: PlaceInfo) {
        guard place.hasValidCoordinates else { return }
        let key = Key(place)
        guard let count = watchers[key] else { return }
        if count > 1 {
            watchers[key] = count - 1
        } else {
            watchers[key] = nil
            renewals.removeValue(forKey: key)?.cancel()
        }
    }

    /// Quantos lugares têm renovação ligada agora.
    var activeRenewalCount: Int { renewals.count }

    /// A marca da Apple, baixada uma vez por endereço: pedidos simultâneos dividem a mesma busca e uma falha é lembrada por 60 s.
    func mark(at url: URL) async -> NSImage? {
        if let image = images[url] { return image }
        if let task = imageTasks[url] { return await task.value }
        if let failed = imageFailures[url], now().timeIntervalSince(failed) < Self.markFailureBackoff { return nil }
        let load = loadImage
        let task = Task { () -> NSImage? in
            guard let data = await load(url) else { return nil }
            return await Self.decodeImage(data)
        }
        imageTasks[url] = task
        let image = await task.value
        imageTasks[url] = nil
        if let image { images[url] = image } else { imageFailures[url] = now() }
        return image
    }

    @concurrent
    private nonisolated static func decodeImage(_ data: Data) async -> sending NSImage? {
        NSImage(data: data)
    }

    static let markFailureBackoff: TimeInterval = 60
    nonisolated static let maximumMarkBytes = 512 * 1_024

    /// Baixa a marca: só https, resposta 200, no máximo 512 KB e 10 s por pedido.
    nonisolated static func downloadImage(_ url: URL) async -> Data? {
        guard url.scheme?.lowercased() == "https" else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        do {
            let output = try await BoundedDownload.load(URLRequest(url: url), using: session) { response in
                guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
                return BoundedDownload.Plan(maximumBytes: maximumMarkBytes, failsAboveMaximum: true)
            }
            return output.data
        } catch {
            let nsError = error as NSError
            log.error(
                "Marca do serviço não baixada (domínio: \(nsError.domain, privacy: .public), código: \(nsError.code, privacy: .public)): \(error.localizedDescription, privacy: .private)"
            )
            return nil
        }
    }
}
