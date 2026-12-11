import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Folha do Gravador: o app não tem como ser lido por outros apps, então a gravação chega arrastada ou escolhida como arquivo.
struct VoiceMemoSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    let onChooseFile: () -> Void

    private final class SheetVisibility {
        var isVisible = true
    }

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isReceiving = false
    @State private var visibility = SheetVisibility()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var name: String { AppleAppCatalog.shared.displayName(for: .voiceMemos) }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: AppleApp.voiceMemos.symbol,
                title: String(localized: "Adicionar do app \(name)", comment: "Título da folha; o valor é o nome do app Gravador"),
                subtitle: String(
                    localized: "Arraste a gravação para cá ou para o mural, ou escolha o arquivo.",
                    comment: "Orientação para importar uma gravação"))
            Divider()
            IntegrationDropZone(
                symbol: "waveform.badge.plus",
                title: String(
                    localized: "Arraste uma gravação do \(name) para cá",
                    comment: "Orientação de arrastar; o valor é o nome do app Gravador"),
                subtitle: String(localized: "Aceita arquivos de áudio.", comment: "Formato aceito pela área de arrastar"),
                onDrop: handleDrop,
                onAudioProviders: handleProviders)
            if let errorMessage {
                ErrorMessageLabel(errorMessage)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("voice-memo-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Escolher arquivo…", comment: "Botão que abre o painel de arquivos"),
                addID: "voice-memo-choose", canAdd: true, onCancel: { dismiss() },
                onAdd: {
                    onChooseFile()
                    dismiss()
                }
            ) {
                Button("Abrir \(name)…") { AppleAppCatalog.shared.open(.voiceMemos) }
                    .accessibilityIdentifier("voice-memo-open")
            }
        }
        .integrationSheetSize()
        .onAppear { visibility.isVisible = true }
        .onDisappear { visibility.isVisible = false }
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
            fail(
                String(
                    localized: "Nenhum arquivo é de áudio. Vídeos (mesmo com som) não são aceitos.",
                    comment: "Erro quando nenhum arquivo arrastado é áudio"))
            return false
        }
        guard session.acceptsNewContent else {
            fail(String(localized: "Este mural não aceita novos itens agora.", comment: "Erro quando o mural não pode receber conteúdo"))
            return false
        }
        let ignored = urls.count - audio.count
        if ignored > 0 {
            AccessibilityNotification.Announcement(
                String(
                    localized: "\(ignored) arquivos ignorados (não são áudio)",
                    comment: "Quantidade de arquivos arrastados que não são áudio")
            ).post()
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = reduceMotion ? nil : .smooth
        Task { await session.importPasted(.files(audio), into: folder, anchor: anchor, animation: animation) }
        dismiss()
        return true
    }

    private func handleProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !isReceiving else { return false }
        guard session.acceptsNewContent else {
            fail(String(localized: "Este mural não aceita novos itens agora.", comment: "Erro quando o mural não pode receber conteúdo"))
            return false
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = reduceMotion ? nil : .smooth
        let session = session
        let visibility = visibility
        isReceiving = true
        errorMessage = nil
        Task {
            let message = await PromisedAudioReceiver.receive(providers) { urls in
                await session.importPasted(.files(urls), into: folder, anchor: anchor, animation: animation)
            }
            if visibility.isVisible { isReceiving = false }
            Self.finishPromisedReceive(
                message: message, isSheetVisible: visibility.isVisible,
                showInSheet: { fail($0) },
                dismissSheet: { dismiss() },
                forwardToBoard: {
                    session.model?.lastError = $0
                    AccessibilityNotification.Announcement($0).post()
                })
        }
        return true
    }

    /// Decide o fechamento ou o destino do erro depois que os arquivos prometidos terminam: com a folha aberta, mostra o erro nela
    /// (e só fecha quando dá certo); se a pessoa já fechou a folha durante a entrega, encaminha a falha para o mural.
    static func finishPromisedReceive(
        message: String?, isSheetVisible: Bool, showInSheet: (String) -> Void, dismissSheet: () -> Void,
        forwardToBoard: (String) -> Void
    ) {
        if let message {
            if isSheetVisible { showInSheet(message) } else { forwardToBoard(message) }
        } else if isSheetVisible {
            dismissSheet()
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}
