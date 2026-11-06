import MuralKit
import SwiftUI

/// Folha do Notas: o app não deixa outros lerem a lista de notas, então a nota chega arrastada ou pelo link copiado.
struct NotesLinkSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    private var name: String { AppleAppCatalog.shared.displayName(for: .notes) }

    /// O que chegou (arrastado como URL ou texto colado), avaliado para o Notas. Pura, para testar.
    static func outcome(for text: String, appName: (AppLinkApp) -> String) -> Result<AppLinkDraft, NotesLinkError> {
        switch AppLinkInput.evaluate(text, for: .notes) {
        case .ready(let draft): .success(draft)
        case .otherApp(let other): .failure(NotesLinkError(message: "Este link é do \(appName(other))."))
        case .empty, .invalid: .failure(NotesLinkError(message: "Este link não é de uma nota."))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.notes.symbol,
                title: "Adicionar do \(name)",
                subtitle:
                    "O \(name) não deixa outros apps lerem a lista de notas. Arraste a nota para cá ou, no \(name), use Compartilhar › Copiar Link e cole."
            )
            Divider()
            IntegrationDropZone(
                symbol: AppleApp.notes.symbol,
                title: "Arraste uma nota do \(name) para cá",
                subtitle: "Ou copie o link da nota e use Colar link.",
                onDrop: handleDrop
            )
            .accessibilityIdentifier("notes-drop-zone")
            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("notes-link-error")
            }
            Divider()
            // Soltar ou colar já adiciona: a ação principal é "Colar link", sem botão "Adicionar" que ficaria sempre desabilitado.
            IntegrationSheetFooter(
                addTitle: "Colar link", addID: "app-link-paste", canAdd: true, onCancel: { dismiss() }, onAdd: paste
            ) {
                Button("Abrir \(name)") { AppleAppCatalog.shared.open(.notes) }
                    .accessibilityIdentifier("app-link-open")
            }
        }
        .frame(minWidth: 440, idealWidth: 560, minHeight: 320, idealHeight: 440)
        .presentationSizing(.form)
    }

    /// Só aqui (gesto da pessoa) a área de transferência é lida.
    private func paste() {
        if let draft = AppLinkInput.pasted(for: .notes) {
            add(draft)
        } else {
            fail("A área de transferência não tem o link de uma nota.")
        }
    }

    // Escolha: só `URL` no arrasto (o Notas entrega o link da nota como URL); texto solto chega por "Colar link".
    private func handleDrop(_ urls: [URL]) -> Bool {
        guard let url = urls.first else { return false }
        switch Self.outcome(for: url.absoluteString, appName: { AppleAppCatalog.shared.displayName(for: AppleApp($0)) }) {
        case .success(let draft): return add(draft)
        case .failure(let error):
            fail(error.message)
            return false
        }
    }

    @discardableResult
    private func add(_ draft: AppLinkDraft) -> Bool {
        if let message = session.addAppLink(draft: draft, into: request.folderID, at: request.anchor) {
            fail(message)
            return false
        }
        dismiss()
        return true
    }

    private func fail(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}

struct NotesLinkError: Error, Equatable {
    let message: String
}
