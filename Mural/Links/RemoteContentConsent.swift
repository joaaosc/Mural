import MuralKit
import Observation
import SwiftUI

/// Quais murais vindos de fora ainda não podem buscar conteúdo da web.
/// Envolve o `RemoteContentConsentStore` para que as telas reajam à permissão.
@MainActor
@Observable
final class RemoteContentConsent {
    @ObservationIgnored private var store: RemoteContentConsentStore
    /// Sobe a cada mudança: o arquivo em si não notifica as telas, e quem leu `isBlocked` relê a view.
    private var revision = 0
    private(set) var temporaryBlocks: Set<BoardID> = []

    init(directory: URL) {
        store = RemoteContentConsentStore(directory: directory)
    }

    func isBlocked(_ id: BoardID) -> Bool {
        _ = revision
        return temporaryBlocks.contains(id) || store.isBlocked(id)
    }

    /// O mural veio de um arquivo, mesmo depois de a pessoa permitir as buscas: nunca roda atalho.
    func isImported(_ id: BoardID) -> Bool {
        _ = revision
        return temporaryBlocks.contains(id) || store.isImported(id)
    }

    func canBlock(_ id: BoardID) -> Bool {
        temporaryBlocks.contains(id) || (isImported(id) && !isBlocked(id))
    }

    static func containsWebContent(_ board: Board) -> Bool {
        board.items.contains { item in
            item.kind == .link || item.kind == .music
                || (item.kind == .text && !NoteMarkdownExport.musicSnapshots(in: item).isEmpty)
                || (item.kind == .appLink
                    && (item.appLink?.app == .weather || item.appLink?.app == .maps
                        || (item.appLink?.app == .books && item.appLink?.book?.artworkURL() != nil)))
        }
    }

    /// Mural recém-importado de um arquivo ou recém-recebido por convite: sem permissão até a pessoa dar.
    func block(_ id: BoardID) {
        MusicLiveSessionStore.shared.purgeAll()
        MusicPlayback.shared.stop(boardID: id)
        MapPlaceResolutionCache.shared.purgeAll()
        MapSnapshotCache.shared.purgeAll()
        do {
            try blockStrictly(id)
        } catch {
            // Se a revogação não chegou ao disco, mantém o bloqueio e permite tentar gravar de novo.
            temporaryBlocks.insert(id)
        }
    }

    /// Registra e persiste o bloqueio antes de publicar um mural importado; falha se o arquivo não puder ser gravado.
    func blockStrictly(_ id: BoardID) throws {
        MusicLiveSessionStore.shared.purgeAll()
        MusicPlayback.shared.stop(boardID: id)
        MapPlaceResolutionCache.shared.purgeAll()
        MapSnapshotCache.shared.purgeAll()
        try store.blockStrictly(id)
        temporaryBlocks.remove(id)
        revision &+= 1
    }

    /// A pessoa permitiu as buscas deste mural.
    func allow(_ id: BoardID) {
        store.allow(id)
        temporaryBlocks.remove(id)
        revision &+= 1
    }

    /// O mural foi apagado.
    func forget(_ id: BoardID) {
        store.forget(id)
        temporaryBlocks.remove(id)
        revision &+= 1
    }
}

extension EnvironmentValues {
    /// O mural da janela pode buscar prévias e capas na internet. `true` fora do app (nas prévias do Xcode).
    @Entry var remoteContentAllowed = true
    /// Verdadeiro na capa do mural e na imagem PNG exportada: omite textos transitórios de rede.
    @Entry var isStaticExport = false
}

extension EnvironmentValues {
    /// O mural é do próprio usuário: não é zona compartilhada por outra pessoa nem arquivo importado (com ou sem permissão). Só nele
    /// um cartão de Atalhos pode rodar o atalho. `false` por padrão (falha fechada); as prévias do Xcode põem `true`.
    @Entry var isOwnBoard = false
}

/// Os dois ambientes de confiança do mural juntos (um modificador só no `RootView`, que já tem uma cadeia longa).
struct BoardTrustEnvironment: ViewModifier {
    let consentBlocked: Bool
    let isOwnBoard: Bool

    func body(content: Content) -> some View {
        content
            .environment(\.remoteContentAllowed, !consentBlocked)
            .environment(\.isOwnBoard, isOwnBoard)
    }
}
