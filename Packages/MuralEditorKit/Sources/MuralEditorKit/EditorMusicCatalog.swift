import MuralKit
import SwiftUI

/// Situação da permissão de acesso ao Apple Music, como a folha de busca a mostra.
public enum EditorMusicAccess: Equatable, Sendable {
    case notDetermined
    case denied
    case restricted
    case granted
}

/// Falhas de busca no catálogo do Apple Music que a interface distingue de erro genérico de rede.
public nonisolated enum EditorMusicSearchError: Error, Equatable, Sendable {
    /// O serviço ou a loja do Apple Music não está disponível para a região da conta.
    case regionUnavailable
    case appAuthorizationFailed
    case accountSignInRequired
    case accountPrivacyAcknowledgementRequired
}

/// A busca no catálogo do Apple Music que "Música…" usa no app principal. O Editor do Buvard não inclui busca de música nem MusicKit.
@MainActor
public protocol EditorMusicCatalog: AnyObject {
    var access: EditorMusicAccess { get }
    func requestAccess() async -> EditorMusicAccess
    /// Procura músicas, álbuns e playlists.
    func search(term: String) async throws -> [MusicSnapshot]
    /// Abre os Ajustes do Sistema para a pessoa reativar Mídia e Apple Music.
    func openPrivacySettings()
}

extension EditorMusicCatalog {
    public func openPrivacySettings() {
        SystemSettingsPane.media.open()
    }
}

/// A linha padrão dos resultados da busca de música: o símbolo do tipo editorial e o título.
struct EditorMusicRow: View {
    let music: MusicSnapshot

    var body: some View {
        HStack(spacing: 10) {
            EditorMusicTile(music: music)
                .frame(width: 32, height: 32)
                .clipShape(.rect(cornerRadius: 5))
            Text(music.title).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A capa editorial padrão do pacote (sem rede nem campos legados do catálogo): cor neutra com o símbolo do tipo.
struct EditorMusicTile: View {
    let music: MusicSnapshot

    var body: some View {
        Color.secondary.opacity(0.22)
            .overlay {
                Image(systemName: EditorSymbols.symbol(of: music.kind))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
    }
}
