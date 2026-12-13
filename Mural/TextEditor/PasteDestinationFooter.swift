import SwiftUI

struct PasteDestinationFooter: View {
    let canPaste: Bool
    let status: PasteStatus
    let warning: String?
    let requestPaste: @MainActor () -> Void
    let close: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PasteDestinationStatusLine(status: status, warning: warning)
            Button("Cancelar", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("paste-destination-cancel")
            Button("Colar", action: requestPaste)
                .buttonStyle(.borderedProminent)
                .disabled(!canPaste)
                .accessibilityIdentifier("paste-destination-paste")
        }
        .padding(16)
    }
}
