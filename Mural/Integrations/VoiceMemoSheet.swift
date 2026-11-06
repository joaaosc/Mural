import SwiftUI
import UniformTypeIdentifiers

/// Folha do Gravador: o app não tem como ser lido por outros apps, então a gravação chega arrastada ou escolhida como arquivo.
struct VoiceMemoSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    let onChooseFile: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    private var name: String { AppleAppCatalog.shared.displayName(for: .voiceMemos) }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.voiceMemos.symbol,
                title: "Adicionar do \(name)",
                subtitle: "O \(name) não tem como ser lido por outros apps: arraste a gravação ou escolha o arquivo.")
            Divider()
            IntegrationDropZone(
                symbol: "waveform.badge.plus",
                title: "Arraste uma gravação do \(name) para cá",
                subtitle: "Aceita arquivos de áudio.",
                onDrop: handleDrop)
            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("voice-memo-error")
            }
            Divider()
            HStack {
                Button("Abrir \(name)") { AppleAppCatalog.shared.open(.voiceMemos) }
                    .accessibilityIdentifier("voice-memo-open")
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Escolher arquivo…") {
                    onChooseFile()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("voice-memo-choose")
            }
            .padding(12)
        }
        .frame(minWidth: 440, idealWidth: 560, minHeight: 320, idealHeight: 440)
        .presentationSizing(.form)
    }

    private func handleDrop(_ urls: [URL]) -> Bool {
        let audio = urls.filter { url in
            url.isFileURL && (UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false)
        }
        guard !audio.isEmpty else {
            fail("Este arquivo não é de áudio.")
            return false
        }
        guard session.acceptsNewContent else {
            fail("Este mural não aceita novos itens agora.")
            return false
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = .smooth
        Task { await session.importPasted(.files(audio), into: folder, anchor: anchor, animation: animation) }
        dismiss()
        return true
    }

    private func fail(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}
