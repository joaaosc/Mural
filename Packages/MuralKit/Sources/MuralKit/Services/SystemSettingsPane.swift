import AppKit

/// Os painéis de Privacidade dos Ajustes do Sistema que o Buvard e o Editor do Buvard sabem abrir.
public enum SystemSettingsPane: Sendable {
    case reminders
    case calendars
    case media
    /// Automação: a permissão de um app controlar outro por Apple Events (o Buvard lendo a lista do Atalhos).
    case automation

    var url: URL? {
        switch self {
        case .reminders: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
        case .calendars: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars")
        case .media: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Media")
        case .automation: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")
        }
    }

    @MainActor
    public func open() {
        guard let url else { return }
        NSWorkspace.shared.open(url)
    }
}

/// O texto de quando uma permissão está bloqueada por Tempo de Uso ou por um perfil de gerenciamento: a pessoa não controla a chave.
public enum RestrictedAccessText {
    public static func message(for app: String) -> String {
        String(
            localized:
                "O acesso ao \(app) está restrito neste Mac, por Tempo de Uso ou por um perfil de gerenciamento. Não dá para mudar por aqui; fale com quem administra o Mac.",
            bundle: #bundle,
            comment:
                "Aviso quando um app não pode pedir uma permissão. O valor é o nome de um app (por exemplo, Apple Música ou app Calendário). «Tempo de Uso» é o recurso do macOS: use o nome oficial no seu idioma."
        )
    }
}
