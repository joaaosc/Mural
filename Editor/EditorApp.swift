import OSLog
import SwiftUI

/// Editor do Mural: app auxiliar que vai dentro do pacote do Mural (`Contents/Helpers`), com ícone, nome e menus próprios,
/// e o próprio contêiner da sandbox. Por enquanto a janela é um espaço reservado; o editor de texto do Mural passa para cá
/// depois. Uma `Window` só: fechar a janela encerra o auxiliar, sem mexer no Mural.
@main
struct EditorApp: App {
    var body: some Scene {
        Window("Editor do Mural", id: "editor") {
            EditorPlaceholderView()
        }
        .defaultSize(width: 720, height: 520)
    }
}

/// Espaço reservado da janela do auxiliar: um campo de texto simples.
struct EditorPlaceholderView: View {
    @State private var text = ""
    #if DEBUG
    @State private var groupProbe = "Pasta do grupo: verificando…"
    #endif

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: $text)
                .font(.body)
                .accessibilityIdentifier("editor-placeholder-text")
            #if DEBUG
            Text(groupProbe)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .accessibilityIdentifier("editor-group-probe")
            #endif
        }
        .frame(minWidth: 360, minHeight: 240)
        #if DEBUG
        .task { groupProbe = SharedGroupProbe.run() }
        #endif
    }
}

#if DEBUG
/// Prova da pasta compartilhada com o Mural (App Group do mesmo time): lê o que o Mural gravou e grava a resposta do auxiliar.
/// Sem aviso do sistema, a leitura e a escrita voltam na hora; com acesso negado, a escrita falha.
enum SharedGroupProbe {
    static let groupIdentifier = "33FPG9442W.com.joaocosta.Mural"
    private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "SharedGroup")

    static func run() -> String {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
        else {
            logger.error("Pasta do grupo indisponível")
            return "Pasta do grupo: indisponível"
        }
        let folder = container.appending(path: "Spike", directoryHint: .isDirectory)
        let start = ContinuousClock.now
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fromMural = (try? String(contentsOf: folder.appending(path: "mural.txt"), encoding: .utf8)) ?? "nada"
            let stamp = Date.now.formatted(.iso8601)
            try "Editor \(stamp)".write(to: folder.appending(path: "editor.txt"), atomically: true, encoding: .utf8)
            let elapsed = ContinuousClock.now - start
            logger.notice(
                "Grupo ok em \(elapsed, privacy: .public); leu do Mural: \(fromMural, privacy: .public); gravou: \(stamp, privacy: .public)"
            )
            return "Pasta do grupo: leu do Mural “\(fromMural)”; gravou “Editor \(stamp)”"
        } catch {
            logger.error("Grupo falhou: \(error.localizedDescription, privacy: .public)")
            return "Pasta do grupo: falhou (\(error.localizedDescription))"
        }
    }
}
#endif

#Preview {
    EditorPlaceholderView()
        .frame(width: 720, height: 520)
}
