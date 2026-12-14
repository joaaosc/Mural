import MuralEditorKit
import SwiftUI

/// O que aconteceu com o último "Colar no Mural…", no canto de baixo à esquerda do editor: esperando a escolha do mural, colado
/// em tal mural, ou por que não deu. Vidro por cima do texto, como a contagem de palavras do outro canto; só informa.
struct DraftStatusLabel: View {
    let status: EditorDraftSender.Status

    var body: some View {
        if let message = status.message {
            Label(message, systemImage: symbol)
                .font(.callout)
                .foregroundStyle(isFailure ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
                .padding(10)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("editor-paste-status")
        }
    }

    private var isFailure: Bool {
        if case .failed = status { true } else { false }
    }

    private var symbol: String {
        switch status {
        case .idle, .waiting: "arrow.up.forward.app"
        case .pasted: "checkmark.circle"
        case .cancelled: "xmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }
}

/// O aviso de que o rascunho guardado não tem tudo (`EditorAutosave.lastSave`), acima da etiqueta do envio: só informa. O rótulo de
/// acessibilidade fica por fora do vidro, e a mudança do texto é anunciada.
struct DraftSaveWarning: View {
    let result: EditorAutosave.SaveResult

    var body: some View {
        let message = TextEditorWording.draftWarning(result)
        ZStack {
            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: .capsule)
                    .padding(10)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(message)
                    .accessibilityIdentifier("editor-draft-warning")
            }
        }
        .onChange(of: message) {
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }
}

#if DEBUG
#Preview("Aviso do rascunho", traits: .sizeThatFitsLayout) {
    VStack(alignment: .leading) {
        DraftSaveWarning(result: .imagesLeftOut(3))
        DraftSaveWarning(result: .notSaved)
    }
    .padding()
}

#Preview("Etiqueta do envio", traits: .sizeThatFitsLayout) {
    VStack(alignment: .leading) {
        DraftStatusLabel(status: .waiting)
        DraftStatusLabel(status: .pasted("Casa"))
        DraftStatusLabel(status: .cancelled)
        DraftStatusLabel(status: .failed("Não foi possível abrir o Buvard."))
    }
    .padding()
}
#endif
