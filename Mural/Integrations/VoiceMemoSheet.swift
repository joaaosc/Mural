import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// Folha do Gravador: o app não tem como ser lido por outros apps, então a gravação chega arrastada ou escolhida como arquivo.
struct VoiceMemoSheet: View {
    let session: BoardWindowSession
    let request: AppSourceRequest
    let onChooseFile: () -> Void

    /// Guarda se a folha ainda está aberta e a tarefa de entrega em curso. Ao iniciar o fechamento (Cancelar, Escolher arquivo ou
    /// `onDisappear`), fecha o estado na hora e cancela a entrega para não importar tarde nem tocar `@State` durante a saída.
    final class ReceiveController {
        private(set) var isOpen = true
        private(set) var activeTask: Task<Void, Never>?
        private var generation = 0

        func reopen() {
            isOpen = true
        }

        func start(_ body: @escaping () async -> Void) {
            activeTask?.cancel()
            generation &+= 1
            let expected = generation
            activeTask = Task {
                await body()
                if self.generation == expected {
                    self.activeTask = nil
                }
            }
        }

        func beginClosing() {
            isOpen = false
            generation &+= 1
            activeTask?.cancel()
            activeTask = nil
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isReceiving = false
    @State private var controller = ReceiveController()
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
                addID: "voice-memo-choose", canAdd: true,
                onCancel: {
                    controller.beginClosing()
                    dismiss()
                },
                onAdd: {
                    controller.beginClosing()
                    onChooseFile()
                    dismiss()
                }
            ) {
                Button("Abrir \(name)…") { AppleAppCatalog.shared.open(.voiceMemos) }
                    .accessibilityIdentifier("voice-memo-open")
            }
        }
        .integrationSheetSize()
        .onAppear { controller.reopen() }
        .onDisappear { controller.beginClosing() }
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
        controller.beginClosing()
        Task { await session.importPasted(.files(audio), into: folder, anchor: anchor, animation: animation) }
        dismiss()
        return true
    }

    private func handleProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !isReceiving, controller.isOpen else { return false }
        guard session.acceptsNewContent else {
            fail(String(localized: "Este mural não aceita novos itens agora.", comment: "Erro quando o mural não pode receber conteúdo"))
            return false
        }
        let folder = request.folderID
        let anchor = request.anchor
        let animation: Animation? = reduceMotion ? nil : .smooth
        let session = session
        let controller = controller
        let previousBoardError = session.model?.lastError
        isReceiving = true
        errorMessage = nil
        controller.start {
            let outcome = await PromisedAudioReceiver.receive(providers) { urls in
                guard controller.isOpen, !Task.isCancelled else { return false }
                return await session.importPasted(.files(urls), into: folder, anchor: anchor, animation: animation)
            }
            guard controller.isOpen else { return }
            isReceiving = false
            let freshBoardError = session.model?.lastError != previousBoardError ? session.model?.lastError : nil
            Self.finishPromisedReceive(
                outcome: outcome, isSheetOpen: controller.isOpen, boardError: freshBoardError,
                showInSheet: { fail($0) },
                dismissSheet: {
                    controller.beginClosing()
                    dismiss()
                })
        }
        return true
    }

    /// Decide o fechamento ou o aviso depois que a entrega e a importação terminam: só fecha quando algum cartão foi criado; em
    /// falha, mostra a mensagem na própria folha (ou o erro novo do mural, se a importação foi recusada) sem fechá-la.
    static func finishPromisedReceive(
        outcome: PromisedAudioReceiver.ReceiveOutcome, isSheetOpen: Bool, boardError: String?,
        showInSheet: (String) -> Void, dismissSheet: () -> Void
    ) {
        guard isSheetOpen else { return }
        switch outcome {
        case .imported:
            dismissSheet()
        case .cancelled:
            break
        case .failed(let message):
            let text =
                message ?? boardError ?? ErrorMessage.message(for: PromisedAudioReceiver.ReceiveError.stagingUnavailable)
            showInSheet(text)
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}
