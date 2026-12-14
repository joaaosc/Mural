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

/// A busca no catálogo do Apple Music que "Música…" usa. O Buvard a liga ao tocador dele; o Editor do Buvard, ao MusicKit direto.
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

/// A linha padrão dos resultados da busca de música: a cor da capa com o símbolo do tipo, o título e o artista.
struct EditorMusicRow: View {
    let music: MusicSnapshot

    var body: some View {
        HStack(spacing: 10) {
            EditorMusicTile(music: music)
                .frame(width: 32, height: 32)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(music.title).lineLimit(1)
                if let subtitle = music.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A capa que o pacote sabe desenhar sem buscar nada: a cor de fundo do catálogo com o símbolo do tipo.
struct EditorMusicTile: View {
    let music: MusicSnapshot

    var body: some View {
        (EditorColor.color(hex: music.backgroundHex) ?? Color.secondary.opacity(0.25))
            .overlay {
                Image(systemName: EditorSymbols.symbol(of: music.kind))
                    .foregroundStyle(EditorColor.color(hex: music.primaryTextHex) ?? .secondary)
                    .accessibilityHidden(true)
            }
    }
}
