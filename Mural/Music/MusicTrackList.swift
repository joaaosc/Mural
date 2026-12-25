import Foundation
import MuralKit
import Observation

/// Faixas de um álbum ou playlist na página do cartão, com o que mostrar enquanto não dá para listar.
@MainActor
@Observable
final class MusicTrackList {
    enum State: Equatable {
        case idle
        /// Faixa ou estação: não há lista.
        case hidden
        case needsAccess
        case denied
        case restricted
        case loading
        case loaded([MusicTrackRow])
        case blocked
        case regionUnavailable
        case unavailable
    }

    private(set) var state: State = .idle

    /// Número do pedido mais novo; resposta de um pedido antigo é descartada.
    @ObservationIgnored private var generation = 0

    /// `remoteContentAllowed` é relido depois de cada espera: a permissão do mural pode cair no meio da consulta.
    func load(
        _ music: MusicSnapshot, playback: MusicPlayback, remoteContentAllowed: @autoclosure @MainActor () -> Bool = true
    ) async {
        generation += 1
        let mine = generation
        guard music.kind == .album || music.kind == .playlist else {
            state = .hidden
            return
        }
        guard remoteContentAllowed() else {
            state = .blocked
            return
        }
        switch playback.access {
        case .notDetermined:
            state = .needsAccess
        case .denied:
            state = .denied
        case .restricted:
            state = .restricted
        case .granted:
            state = .loading
            let result: State
            do {
                let rows = try await playback.tracks(for: music, isAllowed: remoteContentAllowed)
                result = rows.isEmpty ? .unavailable : .loaded(rows)
            } catch MusicPlaybackError.regionUnavailable {
                result = .regionUnavailable
            } catch {
                result = .unavailable
            }
            if mine == generation, !Task.isCancelled { state = remoteContentAllowed() ? result : .blocked }
        }
    }

    /// Pede a permissão (a pedido do botão) e carrega a lista.
    func allowAccess(_ music: MusicSnapshot, playback: MusicPlayback, remoteContentAllowed: () -> Bool) async {
        guard remoteContentAllowed() else {
            await load(music, playback: playback, remoteContentAllowed: false)
            return
        }
        generation += 1
        let mine = generation
        _ = await playback.requestAccess()
        // A autorização do sistema não substitui o consentimento do mural.
        guard !Task.isCancelled, mine == generation else { return }
        await load(music, playback: playback, remoteContentAllowed: remoteContentAllowed())
    }
}
