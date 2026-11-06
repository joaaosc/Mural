import SwiftUI
import UniformTypeIdentifiers

/// Folha do Gravador: o app não tem como ser lido por outros apps, então a gravação chega arrastada ou escolhida como arquivo.
struct VoiceMemoSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    let onChooseFile: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var name: String { AppleAppCatalog.shared.displayName(for: .voiceMemos) }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.voiceMemos.symbol,
                title: "Adicionar do \(name)",
                subtitle: "Arraste a gravação para cá ou para o mural, ou escolha o arquivo.")
            Divider()
            IntegrationDropZone(
                symbol: "waveform.badge.plus",
                title: "Arraste uma gravação do \(name) para cá",
                subtitle: "Aceita arquivos de áudio.",
                onDrop: handleDrop,
                onAudioProviders: handleProviders)
            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("voice-memo-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: "Escolher arquivo…", addID: "voice-memo-choose", canAdd: true, onCancel: { dismiss() },
                onAdd: {
                    onChooseFile()
                    dismiss()
                }
            ) {
                Button("Abrir \(name)") { AppleAppCatalog.shared.open(.voiceMemos) }
                    .accessibilityIdentifier("voice-memo-open")
            }
        }
        .frame(minWidth: 440, idealWidth: 560, minHeight: 320, idealHeight: 440)
        .presentationSizing(.form)
    }

    /// Tipo pelo conteúdo do arquivo, com a extensão como reserva. Vídeo com áudio (.mp4, .mov) não é áudio: fica de fora.
    private static func isAudio(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        return type?.conforms(to: .audio) ?? false
    }

    private func handleDrop(_ urls: [URL]) -> Bool {
        let audio = urls.filter(Self.isAudio)
        guard !audio.isEmpty else {
            fail("Nenhum arquivo é de áudio. Vídeos (mesmo com som) não são aceitos.")
            return false
        }
        guard session.acceptsNewContent else {
            fail("Este mural não aceita novos itens agora.")
            return false
        }
        let ignored = urls.count - audio.count
        if ignored > 0 {
            AccessibilityNotification.Announcement("\(ignored) arquivos ignorados (não são áudio)").post()
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = reduceMotion ? nil : .smooth
        Task { await session.importPasted(.files(audio), into: folder, anchor: anchor, animation: animation) }
        dismiss()
        return true
    }

    private func handleProviders(_ providers: [NSItemProvider]) -> Bool {
        guard session.acceptsNewContent else {
            fail("Este mural não aceita novos itens agora.")
            return false
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = reduceMotion ? nil : .smooth
        let session = session
        Task {
            let message = await PromisedAudioReceiver.receive(providers) { urls in
                await session.importPasted(.files(urls), into: folder, anchor: anchor, animation: animation)
            }
            if let message { fail(message) }
        }
        dismiss()
        return true
    }

    private func fail(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}
