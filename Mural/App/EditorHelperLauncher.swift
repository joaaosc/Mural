#if DEBUG
import AppKit
import OSLog

/// Abre o Editor do Mural, o app auxiliar que vai dentro do pacote (`Contents/Helpers`), com ícone e menus próprios.
/// Só nas compilações de desenvolvimento, pelo item de teste do menu Janela; o "Abrir Editor de Texto" continua abrindo a
/// janela do próprio Mural. Antes de abrir, prova a pasta compartilhada (App Group do mesmo time): grava o recado do
/// Mural e lê o que o auxiliar gravou da última vez.
enum EditorHelperLauncher {
    static let groupIdentifier = "33FPG9442W.com.joaocosta.Mural"
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "EditorAuxiliar")

    /// `Mural.app/Contents/Helpers/Editor do Mural.app`.
    static var helperURL: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/Editor do Mural.app", directoryHint: .isDirectory)
    }

    static func open() {
        probeSharedGroup()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: helperURL, configuration: configuration) { [logger] app, error in
            if let error {
                logger.error("Não abriu o auxiliar: \(error.localizedDescription, privacy: .public)")
            } else {
                logger.notice("Auxiliar aberto: pid \(app?.processIdentifier ?? -1, privacy: .public)")
            }
        }
    }

    private static func probeSharedGroup() {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
        else {
            logger.error("Pasta do grupo indisponível")
            return
        }
        let folder = container.appending(path: "Spike", directoryHint: .isDirectory)
        let start = ContinuousClock.now
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fromEditor = (try? String(contentsOf: folder.appending(path: "editor.txt"), encoding: .utf8)) ?? "nada"
            let stamp = Date.now.formatted(.iso8601)
            try "Mural \(stamp)".write(to: folder.appending(path: "mural.txt"), atomically: true, encoding: .utf8)
            let elapsed = ContinuousClock.now - start
            logger.notice(
                "Grupo ok em \(elapsed, privacy: .public); leu do auxiliar: \(fromEditor, privacy: .public); gravou: \(stamp, privacy: .public)"
            )
        } catch {
            logger.error("Grupo falhou: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
