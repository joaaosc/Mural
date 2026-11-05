import AppKit
import MuralKit
import SwiftUI

/// Os apps da Apple que têm botão na barra de criação, na ordem em que aparecem.
enum AppleApp: String, CaseIterable, Identifiable {
    case notes, shortcuts, voiceMemos, maps, calendar, weather

    var id: String { rawValue }

    var bundleID: String {
        switch self {
        case .notes: "com.apple.Notes"
        case .shortcuts: "com.apple.shortcuts"
        case .voiceMemos: "com.apple.VoiceMemos"
        case .maps: "com.apple.Maps"
        case .calendar: "com.apple.iCal"
        case .weather: "com.apple.weather"
        }
    }

    /// Nome em pt-br para quando o app não está neste Mac.
    var fallbackName: String {
        switch self {
        case .notes: "Notas"
        case .shortcuts: "Atalhos"
        case .voiceMemos: "Gravador"
        case .maps: "Mapas"
        case .calendar: "Calendário"
        case .weather: "Tempo"
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .notes: "note.text"
        case .shortcuts: "square.2.layers.3d"
        case .voiceMemos: "waveform"
        case .maps: "map"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        }
    }

    /// Cor aproximada do ícone, usada no símbolo de reserva.
    var tint: Color {
        switch self {
        case .notes: .yellow
        case .shortcuts: .indigo
        case .voiceMemos, .calendar: .red
        case .maps: .green
        case .weather: .blue
        }
    }

    /// O tipo de cartão que o app gera por link; o Gravador gera áudio (arquivo), não link.
    var appLinkApp: AppLinkApp? {
        switch self {
        case .notes: .notes
        case .shortcuts: .shortcuts
        case .voiceMemos: nil
        case .maps: .maps
        case .calendar: .calendar
        case .weather: .weather
        }
    }

    /// O app da Apple que gera cartões deste tipo de link.
    init(_ app: AppLinkApp) {
        switch app {
        case .notes: self = .notes
        case .shortcuts: self = .shortcuts
        case .maps: self = .maps
        case .calendar: self = .calendar
        case .weather: self = .weather
        }
    }

    var helpText: String {
        switch self {
        case .notes: "Adicionar uma nota do Notas (cole o link copiado)"
        case .shortcuts: "Adicionar um atalho (cole o link copiado)"
        case .voiceMemos: "Adicionar uma gravação do Gravador (arraste-a para o mural ou escolha o arquivo)"
        case .maps: "Adicionar um lugar do Mapas (cole o link copiado)"
        case .calendar: "Adicionar um evento do Calendário"
        case .weather: "Adicionar a previsão do tempo de um lugar"
        }
    }
}

/// Nome localizado, ícone e abertura dos apps da Apple deste Mac. Lidos uma vez e guardados: a barra não toca o disco a cada
/// atualização do `body`.
@MainActor
final class AppleAppCatalog {
    static let shared = AppleAppCatalog()

    /// Ponto de troca para os testes: onde está o app e qual é o nome dele.
    private let locate: (AppleApp) -> URL?
    private let nameAtURL: (URL) -> String
    private var urls: [AppleApp: URL?] = [:]
    private var names: [AppleApp: String] = [:]
    private var icons: [AppleApp: NSImage] = [:]

    init(
        locate: @escaping (AppleApp) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) },
        nameAtURL: @escaping (URL) -> String = { FileManager.default.displayName(atPath: $0.path) }
    ) {
        self.locate = locate
        self.nameAtURL = nameAtURL
    }

    func installedURL(for app: AppleApp) -> URL? {
        if let cached = urls[app] { return cached }
        let url = locate(app)
        urls[app] = .some(url)
        return url
    }

    func isInstalled(_ app: AppleApp) -> Bool { installedURL(for: app) != nil }

    /// O nome do `.app` como o Finder o mostra (já localizado), ou o nome de reserva.
    func displayName(for app: AppleApp) -> String {
        if let cached = names[app] { return cached }
        var name = app.fallbackName
        if let url = installedURL(for: app) {
            // O Finder esconde a extensão `.app` no nome mostrado; tira-a se vier.
            let shown = nameAtURL(url)
            name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
            if name.isEmpty { name = app.fallbackName }
        }
        names[app] = name
        return name
    }

    /// Abre o app (sem o link). Sem o app neste Mac, não faz nada e devolve `false`.
    @discardableResult
    func open(_ app: AppleApp) -> Bool {
        guard let url = installedURL(for: app) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// O ícone real do app em 18 pt; `nil` sem o app instalado.
    func icon(for app: AppleApp) -> NSImage? {
        if let cached = icons[app] { return cached }
        guard let url = installedURL(for: app), let icon = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage else {
            return nil
        }
        icon.size = NSSize(width: 18, height: 18)
        icons[app] = icon
        return icon
    }
}
