import AppKit
import MuralKit
import SwiftUI

/// Os apps da Apple que têm botão na barra de criação, na ordem em que aparecem.
enum AppleApp: String, CaseIterable, Identifiable {
    case notes, shortcuts, voiceMemos, maps, calendar, weather, books, contacts

    var id: String { rawValue }

    /// Apps oferecidos na criação (popover Apps… e menu Arquivo › Adicionar de App). O Notas fica de fora: o app não deixa outros
    /// apps listarem notas; `.notes` segue no tipo só para o cartão e o link colado de murais que já têm notas. O Calendário tem
    /// botão próprio na barra (ao lado de Lembretes…) e item próprio no menu Arquivo. O Livros ocupa no popover o lugar que era dele
    /// e também tem item próprio no menu Arquivo, como o Contatos (que abre o painel de arquivos de vCard, sem folha).
    static let creationSources: [AppleApp] = [.shortcuts, .voiceMemos, .maps, .books, .contacts, .weather]

    var bundleID: String {
        switch self {
        case .notes: "com.apple.Notes"
        case .shortcuts: "com.apple.shortcuts"
        case .voiceMemos: "com.apple.VoiceMemos"
        case .maps: "com.apple.Maps"
        case .calendar: "com.apple.iCal"
        case .weather: "com.apple.weather"
        case .books: "com.apple.iBooksX"
        case .contacts: "com.apple.AddressBook"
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
        case .books: "Livros"
        case .contacts: "Contatos"
        }
    }

    /// SF Symbol do app: mesma linguagem monocromática do resto da barra e do app.
    var symbol: String {
        switch self {
        case .notes: "text.pad.header"
        case .shortcuts: "square.2.layers.3d"
        case .voiceMemos: "waveform"
        case .maps: "map"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .books: "books.vertical"
        case .contacts: "person.crop.circle"
        }
    }

    /// Frase curta do que a pessoa faz ao escolher o app na lista.
    var pickerHint: String {
        switch self {
        case .notes: "Arrastar ou colar uma nota"
        case .shortcuts: "Escolher um atalho"
        case .voiceMemos: "Arrastar uma gravação"
        case .maps: "Buscar um lugar"
        case .calendar: "Escolher um evento"
        case .weather: "Buscar uma cidade"
        case .books: "Buscar um livro"
        case .contacts: "Escolher arquivos de contato"
        }
    }

    /// Cor aproximada do app, usada só para tingir a cápsula do cabeçalho dos cartões.
    var tint: Color {
        switch self {
        case .notes: .yellow
        case .shortcuts: .indigo
        case .voiceMemos, .calendar: .red
        case .maps: .green
        case .weather: .blue
        case .books: .orange
        case .contacts: .brown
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
        case .books: .books
        case .contacts: nil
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
        case .books: self = .books
        }
    }

    var helpText: String {
        switch self {
        case .notes: "Adicionar uma nota do Notas (cole o link copiado)"
        case .shortcuts: "Adicionar um atalho"
        case .voiceMemos: "Adicionar uma gravação do Gravador (arraste-a para cá ou escolha o arquivo)"
        case .maps: "Buscar um endereço ou lugar no Mapas e adicioná-lo ao mural"
        case .calendar: "Adicionar um evento do Calendário"
        case .weather: "Adicionar a previsão do tempo de um lugar"
        case .books: "Buscar um livro na loja do Livros e adicioná-lo ao mural"
        case .contacts: "Escolher arquivos de contato (.vcf) exportados do app Contatos e adicioná-los ao mural"
        }
    }
}

/// Nome localizado e abertura dos apps da Apple deste Mac. Lidos uma vez e guardados: a barra não toca o disco a cada
/// atualização do `body`.
@MainActor
final class AppleAppCatalog {
    static let shared = AppleAppCatalog()

    /// Ponto de troca para os testes: onde está o app e qual é o nome dele.
    private let locate: (AppleApp) -> URL?
    private let nameAtURL: (URL) -> String
    private var urls: [AppleApp: URL?] = [:]
    private var names: [AppleApp: String] = [:]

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

    /// Abre um app pelo identificador do pacote (o Lembretes não é um `AppleApp`: não vira cartão de app).
    @discardableResult
    static func openApp(bundleID: String) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
