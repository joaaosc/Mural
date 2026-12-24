import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// Cria um cartão de música para cada rascunho, na pasta pedida. Capas e metadados vivos vêm sob demanda em RAM pelo MusicKit.
    @discardableResult
    func importMusic(
        _ drafts: [MusicDraft], into folderID: UUID?, at anchor: BoardPoint? = nil, animation: Animation?
    ) -> [UUID] {
        guard acceptsPersistence(for: boardID, generation: presentationGeneration), !isClosed, let model else { return [] }
        let snapshots = drafts.map { SharedFieldPolicy.strippingLegacyCatalogMetadata(from: $0.snapshot) }
        let created = withAnimation(animation) {
            model.importMusic(snapshots, into: folderID, at: anchor)
        }
        if created.isEmpty {
            model.lastError = String(localized: "Nenhuma das músicas copiadas pôde virar um cartão.", comment: "Erro ao colar músicas")
        } else {
            // Como os outros cartões colados: entra no desfazer e o mural vai até ele se nasceu fora da área útil.
            recordCreation(created.count == 1 ? "Adicionar Música" : "Adicionar Músicas", items: Set(created.map(\.id)))
        }
        captureBoardIfNeeded()
        return created.map(\.id)
    }

    /// Toca, pausa ou retoma o cartão de música, pelo tocador do app.
    func toggleMusic(_ itemID: UUID) async {
        guard let model, !isClosed, !isClosing else { return }
        // Pausar algo que já toca sempre funciona; iniciar consulta/reprodução exige consentimento do mural.
        guard musicPlayback.phase(of: itemID) == .playing || allowsRemoteMusicContent() else { return }
        await musicPlayback.toggle(
            itemID, in: model, boardID: boardID, route: route, boardTitle: manifestName, isAllowed: musicPlaybackConsent)
    }

    /// Toca ou pausa a música embutida numa nota, pelo mesmo tocador do cartão solto.
    func toggleEmbeddedMusic(_ embedded: EmbeddedMusic) async {
        guard let model, !isClosed, !isClosing else { return }
        guard musicPlayback.phase(of: embedded.cardID) == .playing || allowsRemoteMusicContent() else { return }
        await musicPlayback.toggle(
            embedded.cardID, in: model, boardID: boardID, route: route, boardTitle: manifestName, embedded: embedded,
            isAllowed: musicPlaybackConsent)
    }

    /// Toca o cartão a partir de uma faixa (`nil`: do começo).
    func playMusic(_ itemID: UUID, startingAt trackID: String?) async {
        guard let model, !isClosed, !isClosing, allowsRemoteMusicContent() else { return }
        await musicPlayback.play(
            itemID, startingAt: trackID, in: model, boardID: boardID, route: route, boardTitle: manifestName,
            isAllowed: musicPlaybackConsent)
    }

    private var musicPlaybackConsent: @MainActor () -> Bool {
        { [exportConsent, boardID] in exportConsent?.isBlocked(boardID) != true }
    }

    func allowsRemoteMusicContent() -> Bool {
        guard !isClosed, !isClosing else { return false }
        if let exportConsent, exportConsent.isBlocked(boardID) { return false }
        return true
    }

    func musicPhase(of itemID: UUID) -> MusicCardPhase {
        musicPlayback.phase(of: itemID)
    }

    /// Abre o item no app Música (ou no navegador, sem o app).
    func openMusicInApp(_ itemID: UUID) {
        guard let music = model?.item(id: itemID)?.music else { return }
        MusicOpener.open(music)
    }
}
