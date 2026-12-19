import AppKit
import MuralKit

/// Abre um item de música no app Música; sem o app, no navegador.
@MainActor
enum MusicOpener {
    static let bundleIdentifier = "com.apple.Music"

    /// O que fazer, decidido sem abrir nada.
    enum Target: Equatable {
        /// Abre o endereço no app Música.
        case urlInMusicApp(URL, app: URL)
        /// Só abre o app Música.
        case musicApp(URL)
        /// Sem o app, abre o endereço no navegador.
        case browser(URL)
        case nothing
    }

    /// O selo promete abrir o item mostrado. Um link genérico ou uma estação não têm esse selo.
    static func showsListenBadge(for music: MusicSnapshot) -> Bool {
        guard music.kind != .station, let url = music.url, ExternalURLPolicy.isAppleMusicWebLink(url),
            WebLink.isCredentialFreeWebAddress(url), let linked = AppleMusicLink.snapshot(from: url), linked.kind == music.kind
        else { return false }
        return music.catalogID == nil || music.catalogID == linked.catalogID
    }

    static func target(for music: MusicSnapshot, musicAppURL: URL?) -> Target {
        // O endereço pode vir de um .mural alheio: só um link do Apple Music é entregue ao app ou ao navegador.
        let url = music.url.flatMap { ExternalURLPolicy.isAppleMusicWebLink($0) ? $0 : nil }
        return switch (url, musicAppURL) {
        case (let url?, let app?): .urlInMusicApp(url, app: app)
        case (nil, let app?): .musicApp(app)
        case (let url?, nil): .browser(url)
        case (nil, nil): .nothing
        }
    }

    static func open(_ music: MusicSnapshot) {
        let workspace = NSWorkspace.shared
        let appURL = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        switch target(for: music, musicAppURL: appURL) {
        case .urlInMusicApp(let url, let app):
            workspace.open([url], withApplicationAt: app, configuration: configuration)
        case .musicApp(let app):
            workspace.openApplication(at: app, configuration: configuration)
        case .browser(let url):
            workspace.open(url)
        case .nothing:
            break
        }
    }
}
