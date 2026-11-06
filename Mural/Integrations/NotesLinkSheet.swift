import AppKit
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

    /// Várias URLs soltas de uma vez: as válidas viram rascunhos, as demais são contadas; `firstFailure` é o motivo da primeira
    /// recusada (para quando nenhuma vale). Pura, para testar.
    static func batch(
        for texts: [String], appName: (AppLinkApp) -> String
    ) -> (drafts: [AppLinkDraft], ignored: Int, firstFailure: NotesLinkError?) {
        var drafts: [AppLinkDraft] = []
        var failure: NotesLinkError?
        var ignored = 0
        for text in texts {
            switch outcome(for: text, appName: appName) {
            case .success(let draft): drafts.append(draft)
            case .failure(let error):
                ignored += 1
                failure = failure ?? error
            }
        }
        return (drafts, ignored, failure)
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
        let board = NSPasteboard.general
        let text =
            AppLinkPasteboardReader.drafts(from: board).first(where: { $0.app == .notes })?.url.absoluteString
            ?? board.string(forType: .string) ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fail("A área de transferência não tem o link de uma nota.")
            return
        }
        // Mesma regra do arrasto: link de outro app diz de qual app é.
        switch Self.outcome(for: text, appName: appName) {
        case .success(let draft): add(draft)
        case .failure(let error): fail(error.message)
        }
    }

    private func appName(_ app: AppLinkApp) -> String { AppleAppCatalog.shared.displayName(for: AppleApp(app)) }

    // Escolha: só `URL` no arrasto (o Notas entrega o link da nota como URL); texto solto chega por "Colar link".
    private func handleDrop(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty else { return false }
        let result = Self.batch(for: urls.map(\.absoluteString), appName: appName)
        guard !result.drafts.isEmpty else {
            fail(result.firstFailure?.message ?? "Este link não é de uma nota.")
            return false
        }
        if result.drafts.count == 1, result.ignored == 0 { return add(result.drafts[0]) }
        // Um só desfazer para todas as notas.
        if let message = session.editRefusalMessage {
            fail(message)
            return false
        }
        guard !session.importAppLinks(result.drafts, into: request.folderID, at: request.anchor, undoName: "Adicionar Notas").isEmpty
        else {
            fail("Estes itens já estão no mural.")
            return false
        }
        if result.ignored > 0 { AccessibilityNotification.Announcement("\(result.ignored) itens ignorados (não são notas)").post() }
        dismiss()
        return true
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
