import AVFoundation
import Foundation
import Observation

/// Tocador dos cartões de áudio: um só para o app inteiro, então tocar um áudio para o que estava tocando. Quem usa (cartão e página)
/// só lê o estado e pede `toggle`; o `AVPlayer` fica aqui dentro.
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

    func isPlaying(_ itemID: UUID) -> Bool { isPlaying && currentItemID == itemID }

    /// Toca, pausa ou retoma. Um áudio diferente do atual troca o tocador (o anterior para).
    func toggle(itemID: UUID, url: URL, owner: ObjectIdentifier) {
        if currentItemID == itemID, let player {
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
        player.play()
        isPlaying = true
    }

    /// Para e solta o tocador.
    func stop() {
        player?.pause()
        player = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        currentItemID = nil
        owner = nil
        isPlaying = false
    }

    /// Para só se o áudio atual foi pedido por este mural (janela ou aba fechando).
    func stop(ownedBy owner: ObjectIdentifier) {
        if self.owner == owner { stop() }
    }

    /// Tempo tocado, em segundos; 0 sem áudio carregado.
    func elapsed() -> TimeInterval {
        guard let seconds = player?.currentTime().seconds, seconds.isFinite else { return 0 }
        return seconds
    }

    func seek(to seconds: TimeInterval) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    /// Chegou ao fim: o próximo "tocar" recomeça do início.
    private func finishedPlaying() {
        player?.seek(to: .zero)
        isPlaying = false
    }
}

/// Duração dos áudios já lidos: cada arquivo é aberto uma vez só, não a cada vez que o cartão reaparece.
@MainActor
final class AudioDurationCache {
    static let shared = AudioDurationCache()

    private let cache = NSCache<NSURL, NSNumber>()

    func cachedDuration(for url: URL) -> TimeInterval? {
        cache.object(forKey: url as NSURL)?.doubleValue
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
