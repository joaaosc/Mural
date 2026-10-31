import AppKit

/// Os painéis de Privacidade dos Ajustes do Sistema que o Mural sabe abrir.
enum SystemSettingsPane {
    case reminders
    case media

    private var url: URL? {
        switch self {
        case .reminders: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
        case .media: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Media")
        }
    }

    @MainActor
    func open() {
        guard let url else { return }
        NSWorkspace.shared.open(url)
    }
}

/// O texto de quando uma permissão está bloqueada por Tempo de Uso ou por um perfil de gerenciamento: a pessoa não controla a chave.
enum RestrictedAccessText {
    static func message(for app: String) -> String {
        "O acesso ao \(app) está restrito neste Mac, por Tempo de Uso ou por um perfil de gerenciamento. "
            + "Não dá para mudar por aqui; fale com quem administra o Mac."
    }
}
