import CoreGraphics
import Foundation
import MuralEditorKit
import MuralKit
import Testing

@testable import Mural

@Suite("Reprodução de música")
@MainActor
struct MusicPlaybackTests {
    private struct Rig {
        let directory: URL
        let model: BoardModel
        let boardID: BoardID
        let ids: [UUID]
        let fake: FakeMusic
        let playback: MusicPlayback
    }

    private func makeRig(
        snapshots: [MusicSnapshot] = [
            MusicSnapshot(kind: .album, catalogID: "100", title: "Álbum A"),
            MusicSnapshot(kind: .song, catalogID: "200", title: "Faixa B"),
        ],
        configure: (FakeMusic) -> Void = { _ in }
    ) async throws -> Rig {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralMusicPlayback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Música")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        try #require(session.restorationPhase == .ready)
        let model = try #require(session.model)
        let ids = session.importMusic(snapshots.map { MusicDraft(snapshot: $0) }, into: nil, artwork: nil, animation: nil)
        try #require(ids.count == snapshots.count)
        let fake = FakeMusic(arguments: [])
        configure(fake)
        return Rig(
            directory: directory, model: model, boardID: session.boardID, ids: ids, fake: fake,
            playback: MusicPlayback(provider: fake))
    }

    private func cleanup(_ rig: Rig) { try? FileManager.default.removeItem(at: rig.directory) }

    @Test("Toca, pausa e retoma o mesmo cartão")
    func playPauseResume() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        let id = rig.ids[0]

        #expect(rig.playback.phase(of: id) == .idle)
        await rig.playback.toggle(id, in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.played.count == 1)
        #expect(rig.playback.currentItemID == id)
        #expect(rig.playback.currentBoardID == rig.boardID)
        #expect(rig.playback.phase(of: id) == .playing)

        await rig.playback.toggle(id, in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.pauseCount == 1)
        #expect(rig.playback.phase(of: id) == .paused)

        await rig.playback.toggle(id, in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.resumeCount == 1)
        #expect(rig.fake.played.count == 1)
        #expect(rig.playback.phase(of: id) == .playing)
        #expect(rig.model.lastError == nil)
    }

    @Test("Outro cartão para o anterior e toca o novo")
    func otherCardStopsPrevious() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)
        await rig.playback.toggle(rig.ids[1], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.stopCount == 1)
        #expect(rig.fake.played.count == 2)
        #expect(rig.playback.currentItemID == rig.ids[1])
        #expect(rig.playback.phase(of: rig.ids[0]) == .idle)
        #expect(rig.playback.phase(of: rig.ids[1]) == .playing)
    }

    @Test("Repassa a faixa inicial")
    func startingAtIsForwarded() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }

        await rig.playback.play(rig.ids[0], startingAt: "faixa-2", in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.first?.1 == "faixa-2")
    }

    @Test("Acesso negado avisa e não toca")
    func deniedAccess() async throws {
        let rig = try await makeRig { $0.access = .denied }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.isEmpty)
        #expect(rig.model.lastError?.hasPrefix("O acesso ao Apple Music está desligado.") == true)
        #expect(rig.playback.currentItemID == nil)
    }

    @Test("Acesso restrito também avisa")
    func restrictedAccess() async throws {
        let rig = try await makeRig { $0.access = .restricted }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.isEmpty)
        #expect(rig.model.lastError != nil)
    }

    @Test("Acesso ainda não decidido pede e toca")
    func notDeterminedAsksThenPlays() async throws {
        let rig = try await makeRig { $0.access = .notDetermined }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.requestAccessCount == 1)
        #expect(rig.fake.played.count == 1)
    }

    @Test("Pedido negado não toca")
    func notDeterminedThenDenied() async throws {
        let rig = try await makeRig {
            $0.access = .notDetermined
            $0.accessAfterRequest = .denied
        }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.requestAccessCount == 1)
        #expect(rig.fake.played.isEmpty)
        #expect(rig.model.lastError != nil)
    }

    @Test("Sem assinatura pede a oferta com o id do catálogo e não toca")
    func subscriptionOffer() async throws {
        let rig = try await makeRig { $0.eligibilityResult = .canSubscribe }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.isEmpty)
        #expect(rig.playback.offer?.catalogID == "100")
        #expect(rig.playback.offer?.boardID == rig.boardID)
        #expect(rig.playback.currentItemID == nil)
    }

    @Test("Conta que não pode tocar avisa")
    func cannotPlay() async throws {
        let rig = try await makeRig { $0.eligibilityResult = .cannotPlay }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.isEmpty)
        #expect(rig.model.lastError == "Esta conta não pode tocar o Apple Music.")
    }

    @Test("Região sem Apple Music avisa com frase própria e não abre oferta")
    func regionUnavailableEligibility() async throws {
        let rig = try await makeRig { $0.eligibilityResult = .regionUnavailable }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.fake.played.isEmpty)
        #expect(rig.playback.offer == nil)
        #expect(rig.model.lastError == MusicPlayback.regionUnavailableMessage)
        #expect(rig.model.lastError == "O Apple Music não está disponível nesta região.")
    }

    @Test("Classificação de elegibilidade e erro regional do MusicKit")
    func regionUnavailableClassification() {
        #expect(
            MusicKitService.eligibility(canPlayCatalogContent: true, canBecomeSubscriber: false, storefrontAvailable: false) == .canPlay)
        #expect(
            MusicKitService.eligibility(canPlayCatalogContent: false, canBecomeSubscriber: true, storefrontAvailable: false)
                == .canSubscribe)
        #expect(
            MusicKitService.eligibility(canPlayCatalogContent: false, canBecomeSubscriber: false, storefrontAvailable: true) == .cannotPlay)
        #expect(
            MusicKitService.eligibility(canPlayCatalogContent: false, canBecomeSubscriber: false, storefrontAvailable: false)
                == .regionUnavailable)
        #expect(MusicKitService.playbackError(for: EditorMusicSearchError.regionUnavailable) == .regionUnavailable)
        #expect(MusicKitService.playbackError(for: MusicPlaybackError.notFound) == .notFound)
        #expect(MusicKitService.playbackError(for: URLError(.notConnectedToInternet)) == .failed)
    }

    @Test("Playlist ambígua avisa com o nome e limpa o atual")
    func ambiguousPlaylist() async throws {
        let rig = try await makeRig(
            snapshots: [MusicSnapshot(kind: .playlist, libraryPlaylistName: "Treino", title: "Treino")]
        ) { $0.playError = .ambiguousPlaylist }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.model.lastError == "Há mais de uma playlist chamada “Treino” na biblioteca.")
        #expect(rig.playback.currentItemID == nil)
        #expect(rig.playback.isLoading == false)
    }

    @Test("Demais erros têm mensagem própria")
    func otherErrors() async throws {
        let cases: [(MusicPlaybackError, String)] = [
            (.notFound, "Não foi possível achar “Álbum A” no Apple Music."),
            (.notPlayable, "Este item não tem como tocar pelo Buvard. Abra no Música."),
            (.regionUnavailable, "O Apple Music não está disponível nesta região."),
            (.failed, "Não foi possível tocar “Álbum A”. Confira a conexão e a conta do Apple Music."),
        ]
        for (error, message) in cases {
            let rig = try await makeRig { $0.playError = error }
            defer { cleanup(rig) }
            await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)
            #expect(rig.model.lastError == message)
            #expect(rig.playback.currentItemID == nil)
        }
    }

    @Test("Playlist própria resolvida grava o libraryID no cartão")
    func resolvedLibraryIDIsSaved() async throws {
        let rig = try await makeRig(
            snapshots: [MusicSnapshot(kind: .playlist, libraryPlaylistName: "Treino", title: "Treino")]
        ) { $0.resolvedLibraryID = "p.ABC" }
        defer { cleanup(rig) }

        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        #expect(rig.model.item(id: rig.ids[0])?.music?.libraryID == "p.ABC")
    }

    @Test("stop(itemID:) só para o cartão atual")
    func stopByItem() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        rig.playback.stop(itemID: rig.ids[1])
        #expect(rig.fake.stopCount == 0)
        #expect(rig.playback.currentItemID == rig.ids[0])

        rig.playback.stop(itemID: rig.ids[0])
        #expect(rig.fake.stopCount == 1)
        #expect(rig.playback.currentItemID == nil)
        #expect(rig.playback.phase(of: rig.ids[0]) == .idle)
    }

    @Test("stop(boardID:) só para o mural atual")
    func stopByBoard() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        rig.playback.stop(boardID: BoardID(rawValue: UUID()))
        #expect(rig.fake.stopCount == 0)
        #expect(rig.playback.currentBoardID == rig.boardID)

        rig.playback.stop(boardID: rig.boardID)
        #expect(rig.fake.stopCount == 1)
        #expect(rig.playback.currentItemID == nil)
        #expect(rig.playback.currentBoardID == nil)
    }

    @Test("stopIfMissing para quando o cartão atual saiu do modelo e ignora o resto")
    func stopIfMissing() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)

        rig.playback.stopIfMissing(in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.stopCount == 0)

        rig.model.delete(rig.ids[1])
        rig.playback.stopIfMissing(in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.stopCount == 0)

        rig.model.delete(rig.ids[0])
        rig.playback.stopIfMissing(in: rig.model, boardID: BoardID(rawValue: UUID()))
        #expect(rig.fake.stopCount == 0)
        rig.playback.stopIfMissing(in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.stopCount == 1)
        #expect(rig.playback.currentItemID == nil)
        #expect(rig.playback.currentBoardID == nil)
    }

    // MARK: Música embutida numa nota

    @Test("Música embutida toca com o id do cartão embutido, guarda a nota dona e não grava no mural")
    func embeddedMusicPlaysWithoutWritingToTheBoard() async throws {
        let rig = try await makeRig(
            snapshots: [MusicSnapshot(kind: .album, catalogID: "100", title: "Álbum A")]
        ) { $0.resolvedLibraryID = "p.XYZ" }
        defer { cleanup(rig) }
        let note = rig.model.createNote()
        let cardID = UUID()
        let music = MusicSnapshot(kind: .playlist, libraryPlaylistName: "Treino", title: "Treino")
        let attachment = NoteAttachment(
            fileName: NoteImageMarkup.cardAttachmentName(for: cardID), pixelWidth: 0, pixelHeight: 0, card: .music(music))
        rig.model.addNoteAttachment(attachment, to: note.id)
        let before = rig.model.board
        let embedded = EmbeddedMusic(cardID: cardID, ownerItemID: note.id, music: music, title: "Treino")

        await rig.playback.toggle(cardID, in: rig.model, boardID: rig.boardID, embedded: embedded)

        #expect(rig.playback.currentItemID == cardID)
        #expect(rig.playback.source?.ownerItemID == note.id)
        #expect(rig.playback.phase(of: cardID) == .playing)
        // O estado resolvido fica só no tocador; o mural continua como estava.
        #expect(rig.playback.source?.music.libraryID == "p.XYZ")
        #expect(rig.model.board == before)
        #expect(rig.model.item(id: note.id)?.embeddedCard(id: cardID) == .music(music))
    }

    @Test("stopIfMissing olha a nota dona: mantém enquanto ela existe e para quando é apagada")
    func stopIfMissingUsesTheOwningNote() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        let note = rig.model.createNote()
        let cardID = UUID()
        let music = MusicSnapshot(kind: .song, catalogID: "300", title: "Faixa C")
        let embedded = EmbeddedMusic(cardID: cardID, ownerItemID: note.id, music: music, title: "Faixa C")
        await rig.playback.toggle(cardID, in: rig.model, boardID: rig.boardID, embedded: embedded)

        rig.playback.stopIfMissing(in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.stopCount == 0)
        #expect(rig.playback.currentItemID == cardID)

        rig.model.delete(note.id)
        rig.playback.stopIfMissing(in: rig.model, boardID: rig.boardID)
        #expect(rig.fake.stopCount == 1)
        #expect(rig.playback.currentItemID == nil)
    }

    @Test("O cartão de música solto continua sem nota dona")
    func looseCardHasNoOwner() async throws {
        let rig = try await makeRig()
        defer { cleanup(rig) }
        await rig.playback.toggle(rig.ids[0], in: rig.model, boardID: rig.boardID)
        #expect(rig.playback.source?.ownerItemID == nil)
    }
}
