import AppKit
import MuralKit

/// Abre ou roda o link de um cartão de app. Tudo passa por `ExternalURLPolicy.allowsOpeningAppLink`: rodar um atalho (que pode
/// fazer qualquer coisa) só vale num mural próprio.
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
    static func openURL(for snapshot: AppLinkSnapshot) -> URL {
        // Tempo: `weather://?lat=…&lng=…` é o formato observado (a Apple não documenta parâmetros); se o app não o entender, `send`
        // abre só o app. Cidade digitada, sem lugar resolvido, abre o link original.
        if snapshot.app == .weather, let place = snapshot.place, place.hasValidCoordinates,
            var components = URLComponents(string: "weather://")
        {
            components.queryItems = [
                URLQueryItem(name: "lat", value: String(place.latitude)), URLQueryItem(name: "lng", value: String(place.longitude)),
            ]
            if let url = components.url { return url }
        }
        guard snapshot.app == .shortcuts, var components = URLComponents(url: snapshot.url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "shortcuts", components.host?.lowercased() == "run-shortcut"
        else { return snapshot.url }
        components.host = "open-shortcut"
        return components.url ?? snapshot.url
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
        send(openURL(for: snapshot), snapshot: snapshot, ownBoard: ownBoard, opener: opener, launchApp: launchApp)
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
        let app = AppleApp(snapshot.app)
        let name = AppleAppCatalog.shared.displayName(for: app)
        let launched = launchApp(app)
        return .failed(
            message: launched
                ? String(localized: "O \(name) não abriu este link.", comment: "Erro ao abrir um link; o valor é o nome do app do sistema")
                : String(localized: "O \(name) não está neste Mac.", comment: "Erro quando o app do sistema não está instalado")
        )
    }
}
