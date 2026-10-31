import SwiftUI

/// Aviso flutuante no topo da janela, com botão para fechar.
struct ErrorBanner: View {
    let message: String
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .lineLimit(3)
                .textSelection(.enabled)
            Button(action: onDismiss) {
                Label("Fechar", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .help("Fechar aviso")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .help(message)
        // O aviso aparece sem a pessoa ter agido nele: a voz só o lê se ele for anunciado.
        .onChange(of: message, initial: true) { _, message in
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
