import AVFoundation
import Combine
import Foundation
import MuralKit
import Observation

/// Tocador dos cartões de áudio: um só para o app inteiro, então tocar um áudio para o que estava tocando. Quem usa (cartão e página)
/// só lê o estado e pede `toggle`; o `AVPlayer` fica aqui dentro.
///
/// O som é do app, não da aba: trocar de aba não o interrompe. Ele para ao tocar outro áudio, ao fechar a janela ou a aba daquele
/// mural (`prepareToClose`), ao apagar o cartão (ou desfazer a criação dele) e quando o arquivo não abre.
@MainActor
@Observable
final class AudioPlaybackController {
    static let shared = AudioPlaybackController()

    /// O cartão cujo áudio está carregado (tocando ou em pausa).
    private(set) var currentItemID: UUID?
    private(set) var isPlaying = false

    @ObservationIgnored private var player: AVPlayer?
    /// Quem pediu (o modelo do mural), para parar ao fechar a janela ou a aba daquele mural.
    @ObservationIgnored private var owner: ObjectIdentifier?
    @ObservationIgnored private var endObserver: (any NSObjectProtocol)?
    /// Observa o estado real do `AVPlayer` e do item: "tocando" segue o tocador, e arquivo que não abre para o tocador.
    @ObservationIgnored private var playerObservers: Set<AnyCancellable> = []
    /// Chamado (no ator principal) quando o arquivo do áudio atual não abre; quem pediu mostra a mensagem.
    @ObservationIgnored private var onFailure: (() -> Void)?

    isolated deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func isPlaying(_ itemID: UUID) -> Bool { isPlaying && currentItemID == itemID }

    /// Toca, pausa ou retoma. Um áudio diferente do atual troca o tocador (o anterior para).
    func toggle(itemID: UUID, url: URL, owner: ObjectIdentifier, onFailure: (() -> Void)? = nil) {
        if currentItemID == itemID, self.owner == owner, let player {
            if let onFailure { self.onFailure = onFailure }
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                player.play()
                isPlaying = true
            }
            return
        }
        stop()
        let item = AVPlayerItem(asset: AVURLAsset.local(url))
        let player = AVPlayer(playerItem: item)
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishedPlaying() }
        }
        self.player = player
        currentItemID = itemID
        self.owner = owner
        self.onFailure = onFailure
        observe(player, item: item)
        player.play()
        isPlaying = true
    }

    /// Para e solta o tocador.
    func stop() {
        player?.pause()
        player = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        playerObservers.removeAll()
        onFailure = nil
        currentItemID = nil
        owner = nil
        isPlaying = false
    }

    /// Para só se o áudio atual foi pedido por este mural (janela ou aba fechando).
    func stop(ownedBy owner: ObjectIdentifier) {
        if self.owner == owner { stop() }
    }

    /// Para se o áudio atual é de um cartão que saiu do mural de `owner` (apagado, ou criação desfeita).
    func stopIfMissing(in model: BoardModel) {
        guard owner == ObjectIdentifier(model), let currentItemID, model.item(id: currentItemID) == nil else { return }
        stop()
    }

    /// Tempo tocado, em segundos; 0 sem áudio carregado.
    func elapsed() -> TimeInterval {
        guard let seconds = player?.currentTime().seconds, seconds.isFinite else { return 0 }
        return seconds
    }

    func seek(to seconds: TimeInterval) {
        guard seconds.isFinite else { return }
        player?.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
    }

    private func observe(_ player: AVPlayer, item: AVPlayerItem) {
        player.publisher(for: \.timeControlStatus, options: [.new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak player] status in
                MainActor.assumeIsolated {
                    guard let self, let player, self.player === player else { return }
                    self.isPlaying = status != .paused
                }
            }
            .store(in: &playerObservers)
        item.publisher(for: \.status, options: [.new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak player] status in
                MainActor.assumeIsolated {
                    guard status == .failed, let self, let player, self.player === player else { return }
                    let report = self.onFailure
                    self.stop()
                    report?()
                }
            }
            .store(in: &playerObservers)
    }

    /// Chegou ao fim: o próximo "tocar" recomeça do início.
    private func finishedPlaying() {
        player?.seek(to: .zero)
        isPlaying = false
    }
}

/// O que se sabe de um arquivo de áudio: ausente, ou presente com a duração (`nil` se não é áudio legível).
enum AudioFileState: Equatable {
    case missing
    case ready(duration: TimeInterval?)
}

/// Estado dos áudios já lidos: cada arquivo é conferido e aberto uma vez só, não a cada vez que o cartão reaparece.
/// "Ausente" também fica guardado, mas por pouco tempo, para um arquivo que volta (desfazer) não ficar marcado.
@MainActor
final class AudioDurationCache {
    static let shared = AudioDurationCache()

    private static let missingLifetime: TimeInterval = 10

    private let cache = NSCache<NSURL, NSNumber>()
    private var missingSince: [URL: Date] = [:]

    func cachedDuration(for url: URL) -> TimeInterval? {
        cache.object(forKey: url as NSURL)?.doubleValue
    }

    /// Resposta imediata, sem tocar o disco; `nil` quando é preciso conferir.
    func cachedState(for url: URL) -> AudioFileState? {
        if let duration = cachedDuration(for: url) { return .ready(duration: duration) }
        if let since = missingSince[url], Date.now.timeIntervalSince(since) < Self.missingLifetime { return .missing }
        return nil
    }

    /// Confere se o arquivo existe (fora do ator principal) e lê a duração.
    func state(for url: URL) async -> AudioFileState {
        if let cached = cachedState(for: url) { return cached }
        let exists = await Self.exists(url)
        guard !Task.isCancelled else { return .missing }
        guard exists else {
            let now = Date.now
            missingSince = missingSince.filter { now.timeIntervalSince($0.value) < Self.missingLifetime }
            if missingSince.count >= 128, let oldest = missingSince.min(by: { $0.value < $1.value }) {
                missingSince[oldest.key] = nil
            }
            missingSince[url] = now
            return .missing
        }
        missingSince[url] = nil
        return .ready(duration: await duration(for: url))
    }

    @concurrent
    private nonisolated static func exists(_ url: URL) async -> Bool {
        !Task.isCancelled && FileManager.default.fileExists(atPath: url.path)
    }

    /// `nil` quando o arquivo não existe ou não é áudio legível.
    func duration(for url: URL) async -> TimeInterval? {
        if let cached = cachedDuration(for: url) { return cached }
        guard let time = try? await AVURLAsset.local(url).load(.duration), time.seconds.isFinite, time.seconds >= 0 else {
            return nil
        }
        cache.setObject(NSNumber(value: time.seconds), forKey: url as NSURL)
        return time.seconds
    }
}
