import SwiftUI

/// A linha de estado da galeria: nada em repouso; "Colando…", "Colado em …" ou o motivo da falha nos outros casos.
struct PasteDestinationStatusLine: View {
    let status: PasteStatus
    /// Um aviso de um colar que deu certo (uma imagem perdida).
    var warning: String?

    /// O texto da linha, o mesmo que a pessoa vê; `nil` em repouso.
    private var spokenText: String? {
        switch status {
        case .idle: nil
        case .pasting: String(localized: "Colando…")
        case .pasted(let message):
            warning.map {
                String(
                    localized: "\(message). \($0)",
                    comment: "Confirmação de colagem com aviso; valores: resultado da entrega e aviso sobre conteúdo que não foi colado")
            } ?? message
        case .failed(let message): message
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            switch status {
            case .idle:
                EmptyView()
            case .pasting:
                ProgressView().controlSize(.small)
                Text("Colando…")
            case .pasted(let message):
                Image(systemName: warning == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(warning == nil ? .green : .orange)
                Text(spokenText ?? message)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message)
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(minHeight: 20)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("paste-destination-status")
        .onChange(of: spokenText, initial: true) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
    }
}
