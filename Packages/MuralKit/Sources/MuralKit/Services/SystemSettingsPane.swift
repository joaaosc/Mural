import AppKit

/// Os painéis de Privacidade indicados pelo Buvard e pelo Editor do Buvard.
public enum SystemSettingsPane: Sendable {
    case reminders
    case calendars
    case media
    /// Automação: a permissão de um app controlar outro por Apple Events (o Buvard lendo a lista do Atalhos).
    case automation

    static let appBundleIdentifier = "com.apple.systempreferences"

    /// A interface informa o caminho do painel, que os Ajustes do Sistema não expõem por API pública.
    @MainActor
    public func open() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: Self.appBundleIdentifier) else { return }
        workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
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
