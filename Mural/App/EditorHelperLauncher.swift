import AppKit
import MuralEditorKit
import OSLog

/// Abre o editor de texto pelo caminho escolhido nos Ajustes (`editorAsSeparateApp`): o Editor do Buvard, o app auxiliar que vai
/// dentro do pacote (`Contents/Helpers`), com ícone e menus próprios; ou, com a opção desligada, a janela do editor dentro do
/// próprio Mural. É o que o painel da barra de menus e o menu Janela chamam.
enum EditorHelperLauncher {
    /// A chave da preferência; ligada quando não há valor guardado.
    static let separateAppKey = "editorAsSeparateApp"
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "EditorAuxiliar")

    /// `Buvard.app/Contents/Helpers/Editor do Buvard.app`.
    static var helperURL: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/Editor do Buvard.app", directoryHint: .isDirectory)
    }

    /// O editor abre como app separado (o padrão). `bool(forKey:)` também lê o "NO" dos argumentos de lançamento, que chega como
    /// texto.
    static func usesSeparateApp(_ defaults: UserDefaults = AppearancePreferences.appDefaults) -> Bool {
        defaults.object(forKey: separateAppKey) == nil ? true : defaults.bool(forKey: separateAppKey)
    }

    /// Guarda a escolha dos Ajustes. Um argumento de lançamento (`-editorAsSeparateApp NO`) continua valendo até o app sair.
    static func setUsesSeparateApp(_ isOn: Bool, defaults: UserDefaults = AppearancePreferences.appDefaults) {
        defaults.set(isOn, forKey: separateAppKey)
    }

    /// Abre o editor em branco pelo caminho da preferência. No app separado, o texto é dele: se ele já está aberto, só volta para a
    /// frente com o que tinha. Na janela do Buvard, vale `TextEditorSession.openBlank()`.
    static func openEditor(defaults: UserDefaults = AppearancePreferences.appDefaults) {
        if usesSeparateApp(defaults) {
            openHelper()
        } else {
            TextEditorSession.shared.openBlank()
        }
    }

    /// Traz para a frente a janela do editor que já está aberta, sem limpar o texto (menu Janela › "Abrir Editor de Texto").
    static func showEditor(defaults: UserDefaults = AppearancePreferences.appDefaults) {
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
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural.Editor")
            .filter { !$0.isTerminated }.compactMap(\.bundleURL)
        let marker =
            MuralHostLifecyclePolicy.isHostRunning(helperURL, among: running)
            ? nil : MuralHostLifecyclePolicy.launchMarker(for: Bundle.main.bundleURL)
        if let marker {
            do { try MuralHostLifecyclePolicy.recordLaunch(at: marker) } catch {
                logger.error("Não foi possível registrar a abertura do Editor.")
            }
        }
        // Sem argumentos: o sistema ignora os que um app em sandbox passa a outro (`NSWorkspace.OpenConfiguration.arguments`), então
        // o auxiliar nunca sabe que está num teste de interface e usa o próprio contêiner de verdade.
        NSWorkspace.shared.openApplication(at: helperURL, configuration: configuration) { [logger] app, error in
            if let error {
                if let marker { try? FileManager.default.removeItem(at: marker) }
                let nsError = error as NSError
                logger.error(
                    "Não abriu o auxiliar (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)): \(error.localizedDescription, privacy: .private)"
                )
            } else {
                logger.notice("Auxiliar aberto: pid \(app?.processIdentifier ?? -1, privacy: .public)")
            }
        }
    }
}
