import MuralKit
import SwiftUI

/// Página de um cartão de app: cabeçalho grande com o nome do app, o título e os botões "Abrir no <App>", "Copiar Link" e, no
/// Atalhos de um mural próprio, "Rodar".
struct AppLinkDetailView: View {
    let item: BoardItem
    let model: BoardModel

    @Environment(\.isOwnBoard) private var isOwnBoard

    var body: some View {
        if let snapshot = item.appLink {
            let app = AppleApp(snapshot.app)
            let name = AppleAppCatalog.shared.displayName(for: app)
            VStack(spacing: 14) {
                AppLinkHeader(app: app)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(3)
                if let subtitle = snapshot.subtitle {
                    Text(subtitle).foregroundStyle(.secondary).lineLimit(3)
                }
                HStack {
                    Button("Abrir no \(name)") { report(AppLinkOpener.open(snapshot, ownBoard: isOwnBoard)) }
                        .accessibilityIdentifier("app-link-open-in-app")
                    if AppLinkOpener.canRun(snapshot, ownBoard: isOwnBoard) {
                        Button("Rodar") { report(AppLinkOpener.run(snapshot, ownBoard: isOwnBoard)) }
                            .accessibilityIdentifier("shortcut-run-detail")
                    }
                    Button("Copiar Link") { PasteboardExporter.copy(item, from: model) }
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 110)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(item.title)
        }
    }

    private func report(_ outcome: AppLinkOpener.Outcome) {
        if case .failed(let message) = outcome { model.lastError = message }
    }
}
