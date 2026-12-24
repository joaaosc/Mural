import AppKit
import MuralKit

/// Abre o app ou o link de um cartão. Endereços abertos pelo sistema passam por `ExternalURLPolicy.allowsOpeningAppLink`.
@MainActor
enum AppLinkOpener {
    enum Outcome: Equatable {
        case opened
        /// A política recusou (por exemplo, rodar atalho em mural recebido).
        case refused
        /// O sistema não abriu o link (app ausente ou link que o app não entende); o app foi aberto sozinho, se existe.
        case failed(message: String)
    }

    /// O endereço que "Abrir" usa: o do cartão, mas um `run-shortcut` abre o atalho para ver, não o roda.
    private static func openURL(for snapshot: AppLinkSnapshot) -> URL {
        guard snapshot.app == .shortcuts, var components = URLComponents(url: snapshot.url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "shortcuts", components.host?.lowercased() == "run-shortcut"
        else { return snapshot.url }
        components.host = "open-shortcut"
        return components.url ?? snapshot.url
    }

    /// Os esquemas internos ainda identificam cartões gravados. A abertura é só pelo app.
    private static func applicationOnly(for url: URL) -> AppleApp? {
        switch url.scheme?.lowercased() {
        case "ical": .calendar
        case "weather": .weather
        default: nil
        }
    }

    static func openingTitle(for snapshot: AppLinkSnapshot) -> String {
        let name = AppleAppCatalog.shared.displayName(for: AppleApp(snapshot.app))
        if applicationOnly(for: snapshot.url) != nil {
            return String(localized: "Abrir o app \(name)", comment: "Abre o app cujo nome aparece no botão.")
        }
        if snapshot.app == .weather {
            return String(localized: "Abrir link", comment: "Abre o endereço web já associado ao cartão.")
        }
        if snapshot.app == .books, AppLinkClassifier.isOpenLibraryBookURL(snapshot.url) {
            return String(
                localized: "Abrir na Open Library",
                comment: "Botão que abre a ficha de um livro na Open Library no navegador.")
        }
        return String(localized: "Abrir no \(name)", comment: "Legenda do cartão de um app da Apple. O valor é o nome do app, como Notas.")
    }

    /// O endereço que "Rodar" usa; `nil` se o cartão não é de um atalho `shortcuts://` (o link do iCloud não roda).
    static func runURL(for snapshot: AppLinkSnapshot) -> URL? {
        guard snapshot.app == .shortcuts, var components = URLComponents(url: snapshot.url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "shortcuts", ["run-shortcut", "open-shortcut"].contains(components.host?.lowercased())
        else { return nil }
        components.host = "run-shortcut"
        return components.url
    }

    /// O cartão tem o botão Rodar: atalho `shortcuts://` num mural próprio.
    static func canRun(_ snapshot: AppLinkSnapshot, ownBoard: Bool) -> Bool {
        ownBoard && runURL(for: snapshot) != nil
    }

    static func open(
        _ snapshot: AppLinkSnapshot, ownBoard: Bool, opener: (URL) -> Bool = { NSWorkspace.shared.open($0) },
        launchApp: (AppleApp) -> Bool = { AppleAppCatalog.shared.open($0) }
    ) -> Outcome {
        if let app = applicationOnly(for: snapshot.url) {
            guard app == AppleApp(snapshot.app) else { return .refused }
            if launchApp(app) { return .opened }
            return missingApp(named: AppleAppCatalog.shared.displayName(for: app))
        }
        return send(openURL(for: snapshot), snapshot: snapshot, ownBoard: ownBoard, opener: opener, launchApp: launchApp)
    }

    static func run(
        _ snapshot: AppLinkSnapshot, ownBoard: Bool, opener: (URL) -> Bool = { NSWorkspace.shared.open($0) },
        launchApp: (AppleApp) -> Bool = { AppleAppCatalog.shared.open($0) }
    ) -> Outcome {
        guard canRun(snapshot, ownBoard: ownBoard), let url = runURL(for: snapshot) else { return .refused }
        return send(url, snapshot: snapshot, ownBoard: ownBoard, opener: opener, launchApp: launchApp)
    }

    private static func send(
        _ url: URL, snapshot: AppLinkSnapshot, ownBoard: Bool, opener: (URL) -> Bool, launchApp: (AppleApp) -> Bool
    ) -> Outcome {
        guard ExternalURLPolicy.allowsOpeningAppLink(url, ownBoard: ownBoard) else { return .refused }
        if opener(url) { return .opened }
        if snapshot.app == .books, AppLinkClassifier.isOpenLibraryBookURL(snapshot.url) {
            return .failed(
                message: String(
                    localized: "Não foi possível abrir este livro na Open Library.",
                    comment: "Erro ao abrir uma referência de livro na Open Library."))
        }
        let app = AppleApp(snapshot.app)
        let name = AppleAppCatalog.shared.displayName(for: app)
        guard launchApp(app) else { return missingApp(named: name) }
        return .failed(
            message: String(
                localized: "O \(name) não abriu este link.", comment: "Erro ao abrir um link; o valor é o nome do app do sistema"))
    }

    private static func missingApp(named name: String) -> Outcome {
        .failed(message: String(localized: "O \(name) não está neste Mac.", comment: "Erro quando o app do sistema não está instalado"))
    }
}
