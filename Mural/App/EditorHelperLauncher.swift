import AppKit
import MuralEditorKit
import OSLog

/// Abre o editor de texto pelo caminho escolhido nos Ajustes (`editorAsSeparateApp`): o Editor do Mural, o app auxiliar que vai
/// dentro do pacote (`Contents/Helpers`), com ícone e menus próprios; ou, com a opção desligada, a janela do editor dentro do
/// próprio Mural. É o que o painel da barra de menus e o menu Janela chamam.
enum EditorHelperLauncher {
    /// A chave da preferência; ligada quando não há valor guardado.
    static let separateAppKey = "editorAsSeparateApp"
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "EditorAuxiliar")

    /// `Mural.app/Contents/Helpers/Editor do Mural.app`.
    static var helperURL: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/Editor do Mural.app", directoryHint: .isDirectory)
    }

    /// O editor abre como app separado (o padrão). `bool(forKey:)` também lê o "NO" dos argumentos de lançamento, que chega como
    /// texto.
    static func usesSeparateApp(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: separateAppKey) == nil ? true : defaults.bool(forKey: separateAppKey)
    }

    /// Guarda a escolha dos Ajustes. Um argumento de lançamento (`-editorAsSeparateApp NO`) continua valendo até o app sair.
    static func setUsesSeparateApp(_ isOn: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isOn, forKey: separateAppKey)
    }

    /// Abre o editor em branco pelo caminho da preferência. No app separado, o texto é dele: se ele já está aberto, só volta para a
    /// frente com o que tinha. Na janela do Mural, vale `TextEditorSession.openBlank()`.
    static func openEditor(defaults: UserDefaults = .standard) {
        if usesSeparateApp(defaults) {
            openHelper()
        } else {
            TextEditorSession.shared.openBlank()
        }
    }

    /// Traz para a frente a janela do editor que já está aberta, sem limpar o texto (menu Janela › "Abrir Editor de Texto").
    static func showEditor(defaults: UserDefaults = .standard) {
        if usesSeparateApp(defaults) {
            openHelper()
        } else {
            TextEditorOpener.shared.open()
        }
    }

    /// Abre o auxiliar, ou o traz para a frente se ele já roda: nunca uma segunda cópia.
    static func openHelper() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        #if DEBUG
        // Nos testes de interface, o auxiliar leva os argumentos de teste para devolvê-los ao Mural que ele abrir (`MuralLink`).
        if LaunchConfiguration.isUITesting { configuration.arguments = Array(ProcessInfo.processInfo.arguments.dropFirst()) }
        #endif
        NSWorkspace.shared.openApplication(at: helperURL, configuration: configuration) { [logger] app, error in
            if let error {
                logger.error("Não abriu o auxiliar: \(error.localizedDescription, privacy: .public)")
            } else {
                logger.notice("Auxiliar aberto: pid \(app?.processIdentifier ?? -1, privacy: .public)")
            }
        }
    }
}
