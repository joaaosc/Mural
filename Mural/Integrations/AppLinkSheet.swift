import AppKit
import MuralKit
import SwiftUI

/// O pedido de uma folha de app. O destino (pasta e ponto do mural) é o de quando a folha abriu, como `beginFileImport` faz: a
/// navegação pode mudar enquanto a folha está aberta, e o cartão não pode ir parar em outro lugar.
struct AppLinkRequest: Identifiable {
    let id = UUID()
    let app: AppLinkApp
    let folderID: UUID?
    let anchor: BoardPoint?
}

/// Folha para colar, soltar ou digitar o link de um app da Apple e criar o cartão.
struct AppLinkSheet: View {
    let app: AppLinkApp
    /// Devolve a mensagem de erro, ou `nil` quando o cartão foi criado.
    var onAdd: (AppLinkDraft) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?

    private var appleApp: AppleApp { AppleApp(app) }
    private var name: String { AppleAppCatalog.shared.displayName(for: appleApp) }
    private var input: AppLinkInput { AppLinkInput.evaluate(text, for: app) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Group {
                    if let icon = AppleAppCatalog.shared.icon(for: appleApp) {
                        Image(nsImage: icon)
                    } else {
                        Image(systemName: appleApp.fallbackSymbol).foregroundStyle(appleApp.tint)
                    }
                }
                .accessibilityHidden(true)
                Text("Adicionar do \(name)").font(.headline)
            }
            Text(app.sheetInstruction)
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("Link", text: $text)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("app-link-field")
                .onSubmit(add)
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first else { return false }
                    text = url.absoluteString
                    return true
                }
            if let message = errorMessage ?? inlineError {
                Text(message).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Button("Abrir \(name)") { AppleAppCatalog.shared.open(appleApp) }
                    .accessibilityIdentifier("app-link-open")
                // Leitura explícita, por gesto: ler a área de transferência ao abrir faria o macOS pedir permissão sem contexto.
                Button("Colar", action: paste)
                    .accessibilityIdentifier("app-link-paste")
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Adicionar", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(input.draft == nil)
                    .accessibilityIdentifier("app-link-add")
            }
        }
        .padding(20)
        .frame(width: 420)
        .onExitCommand { dismiss() }
        .onChange(of: text) { errorMessage = nil }
    }

    /// O link já copiado daquele app (ou, sem ele, o texto copiado) preenche o campo.
    private func paste() {
        if let draft = AppLinkPasteboardReader.drafts(from: .general).first(where: { $0.app == app }) {
            text = draft.url.absoluteString
        } else if let copied = NSPasteboard.general.string(forType: .string) {
            text = copied.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Erro enquanto se digita: o link é de outro app.
    private var inlineError: String? {
        if case .otherApp = input { return "Este link não é do \(name)." }
        if case .invalid = input { return "Este texto não é um link do \(name)." }
        return nil
    }

    private func add() {
        guard let draft = input.draft else { return }
        if let message = onAdd(draft) {
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            dismiss()
        }
    }
}
