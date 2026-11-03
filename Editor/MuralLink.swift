import AppKit

/// O caminho do auxiliar até o Mural que o contém (`Mural.app/Contents/Helpers/Editor do Mural.app`).
enum MuralLink {
    /// O Mural que contém este auxiliar; `nil` quando o auxiliar roda fora dele (de uma pasta de build, por exemplo).
    static func containingMural(of helper: URL = Bundle.main.bundleURL) -> URL? {
        let helpers = helper.deletingLastPathComponent()
        let app = helpers.deletingLastPathComponent().deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers", app.pathExtension == "app" else { return nil }
        return app
    }

    /// Nos testes de interface, o Mural aberto pelo auxiliar (porque estava fechado) recebe de volta os argumentos de teste que o
    /// Mural em teste passou ao auxiliar (`EditorHelperLauncher`): sem eles, ele abriria a biblioteca de verdade. Os argumentos só
    /// valem quando o app é aberto, não quando ele já roda. Fora dos testes, nenhum.
    static func testArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> [String] {
        #if DEBUG
        guard arguments.contains("-uiTesting") else { return [] }
        return Array(arguments.dropFirst())
        #else
        return []
        #endif
    }

    /// Abre o endereço no Mural que contém o auxiliar, e não em outra cópia do Mural que o sistema conheça (a instalada, uma de
    /// desenvolvimento): o rascunho é deste par de apps. Fora do pacote, o sistema escolhe o app pelo esquema `mural`.
    static func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.arguments = testArguments()
        let mural = containingMural()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let finished: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
            if let mural {
                NSWorkspace.shared.open([url], withApplicationAt: mural, configuration: configuration, completionHandler: finished)
            } else {
                NSWorkspace.shared.open(url, configuration: configuration, completionHandler: finished)
            }
        }
    }
}
