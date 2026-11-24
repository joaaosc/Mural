import AppKit

/// O caminho do auxiliar até o Buvard que o contém (`Buvard.app/Contents/Helpers/Editor do Buvard.app`).
enum MuralLink {
    /// O Buvard que contém este auxiliar; `nil` quando o auxiliar roda fora dele (de uma pasta de build, por exemplo).
    static func containingMural(of helper: URL = Bundle.main.bundleURL) -> URL? {
        let helpers = helper.deletingLastPathComponent()
        let app = helpers.deletingLastPathComponent().deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers", app.pathExtension == "app" else { return nil }
        return app
    }

    /// Abre o endereço no Mural que contém o auxiliar, e não em outra cópia do Buvard que o sistema conheça (a instalada, uma de
    /// desenvolvimento): o rascunho é deste par de apps. Fora do pacote, o sistema escolhe o app pelo esquema `mural`.
    ///
    /// Sem argumentos de teste: o sistema ignora os que um app em sandbox passa a outro (`NSWorkspace.OpenConfiguration.arguments`).
    /// Um Mural FECHADO aberto daqui é sempre o de verdade, com a biblioteca e o iCloud da pessoa, mesmo num teste de interface.
    static func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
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
