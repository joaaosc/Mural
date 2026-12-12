import Foundation
import OSLog
import Observation

/// Leva o texto do editor ao Buvard: grava o rascunho na caixa de saída do grupo (`EditorOutbox`), abre
/// `mural://paste?draft=<id>` (quem abre é o app, `openURL`) e espera a resposta do Buvard para dizer o que aconteceu.
///
/// A resposta é procurada por sondagem leve (um arquivo a cada segundo, por até 15 minutos): a espera acaba no recibo do colar, no
/// aviso de que a galeria fechou sem colar, num envio novo, quando a pessoa volta a escrever ou no prazo. Com a resposta, a pasta
/// do rascunho é apagada. O texto continua no editor depois de colar, como no editor do próprio Mural. A gravação do rascunho roda
/// fora do ator principal.
@Observable
public final class EditorDraftSender {
    /// O que aconteceu com o último envio.
    public nonisolated enum Status: Equatable, Sendable {
        case idle
        /// O Buvard abriu a galeria e a pessoa ainda não colou.
        case waiting
        /// O texto entrou no mural com este nome.
        case pasted(String)
        /// A galeria do Buvard fechou sem colar.
        case cancelled
        case failed(String)

        /// A frase da etiqueta; `nil` sem nada a dizer.
        public var message: String? {
            switch self {
            case .idle: nil
            case .waiting:
                String(
                    localized: "Escolha o mural na janela do Buvard…", bundle: #bundle,
                    comment:
                        "Etiqueta do Editor do Buvard: espera a pessoa escolher, na janela do Buvard, o mural que recebe o texto. 'Mural' é o quadro do app."
                )
            case .pasted(let board):
                String(
                    localized: "Colado em \(board)", bundle: #bundle,
                    comment: "Etiqueta do Editor do Buvard depois de colar o texto. O valor é o nome do mural que o recebeu.")
            case .cancelled:
                String(
                    localized: "Cancelado no Buvard", bundle: #bundle,
                    comment: "Etiqueta do Editor do Buvard: a pessoa fechou a escolha do mural no Buvard sem colar o texto.")
            case .failed(let reason): reason
            }
        }
    }

    public private(set) var status: Status = .idle

    @ObservationIgnored private let outbox: EditorOutbox?
    @ObservationIgnored private let openURL: @MainActor (URL) async throws -> Void
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let watchLimit: Duration
    @ObservationIgnored private let cancelledDisplay: Duration
    @ObservationIgnored private var watch: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Envio")

    /// - Parameter cancelledDisplay: quanto "Cancelado no Buvard" fica à vista antes de a etiqueta sumir.
    public init(
        outbox: EditorOutbox?, pollInterval: Duration = .seconds(1), watchLimit: Duration = .seconds(15 * 60),
        cancelledDisplay: Duration = .seconds(4), openURL: @escaping @MainActor (URL) async throws -> Void
    ) {
        self.outbox = outbox
        self.pollInterval = pollInterval
        self.watchLimit = watchLimit
        self.cancelledDisplay = cancelledDisplay
        self.openURL = openURL
    }

    /// A falha de abrir o Buvard, a mesma nos dois pontos em que isso pode acontecer.
    private static var couldNotOpenMural: String {
        String(
            localized: "Não foi possível abrir o Buvard.", bundle: #bundle,
            comment: "Erro do Editor do Buvard: o Buvard não abriu para receber o texto.")
    }

    /// Envia o documento ao Buvard. Um envio novo encerra a espera do anterior (o rascunho dele fica para a varredura).
    public func send(_ document: TextEditorDocument) {
        watch?.cancel()
        guard let outbox else {
            status = .failed(
                String(
                    localized: "A pasta compartilhada com o Buvard não está disponível.", bundle: #bundle,
                    comment: "Erro do Editor do Buvard: a pasta em que o texto é entregue ao Buvard não pôde ser aberta."))
            return
        }
        let contents = TextEditorDraft.Contents(document)
        status = .waiting
        watch = Task { [weak self, openURL] in
            let id: UUID
            do {
                id = try await outbox.send(contents)
            } catch {
                Self.logger.error("Rascunho não gravado: \(String(describing: error), privacy: .private)")
                guard !Task.isCancelled else { return }
                let advice = (error as? TextEditorDraft.Failure)?.advice
                self?.status = .failed(
                    advice
                        ?? String(
                            localized: "Não foi possível preparar o texto para o Buvard.", bundle: #bundle,
                            comment: "Erro do Editor do Buvard: o texto não pôde ser gravado para seguir ao Buvard."))
                return
            }
            // A pessoa voltou a escrever (ou enviou de novo) enquanto o rascunho era gravado: ele não vai.
            guard !Task.isCancelled else {
                await outbox.removeAsync(id)
                return
            }
            guard let pasteURL = EditorOutbox.pasteURL(for: id) else {
                await outbox.removeAsync(id)
                guard !Task.isCancelled else { return }
                self?.status = .failed(Self.couldNotOpenMural)
                return
            }
            do {
                try await openURL(pasteURL)
            } catch {
                guard !Task.isCancelled else {
                    await outbox.removeAsync(id)
                    return
                }
                Self.logger.error("O Buvard não abriu: \(error.localizedDescription, privacy: .private)")
                await outbox.removeAsync(id)
                guard !Task.isCancelled else { return }
                self?.status = .failed(Self.couldNotOpenMural)
                return
            }
            await self?.waitForOutcome(id, in: outbox)
        }
    }

    /// A pessoa voltou a escrever: a etiqueta de um envio já resolvido some, e a espera de um envio em andamento acaba (o rascunho
    /// fica na pasta, para o Buvard ainda colar se a galeria estiver aberta, e a varredura o apaga depois).
    public func textDidChange() {
        switch status {
        case .waiting, .pasted, .cancelled, .failed:
            watch?.cancel()
            watch = nil
            status = .idle
        case .idle: break
        }
    }

    /// Espera o envio em andamento terminar (resposta, falha ou prazo). Para os testes.
    func waitUntilSettled() async {
        await watch?.value
    }

    /// A resposta costuma vir em segundos; depois do primeiro minuto a pessoa está longe do Buvard, e conferir a pasta a cada
    /// `base` por até 15 min é despertar à toa: a espera passa a 5 vezes `base`.
    nonisolated static func pollDelay(base: Duration, elapsed: Duration) -> Duration {
        elapsed < .seconds(60) ? base : base * 5
    }

    /// A espera até a próxima conferência, sem passar do que falta para o prazo: a última espera não estende o prazo total.
    nonisolated static func waitDelay(base: Duration, elapsed: Duration, remaining: Duration) -> Duration {
        min(pollDelay(base: base, elapsed: elapsed), max(.zero, remaining))
    }

    private func waitForOutcome(_ id: UUID, in outbox: EditorOutbox) async {
        let clock = ContinuousClock()
        let start = clock.now
        let deadline = start + watchLimit
        while !Task.isCancelled, clock.now < deadline {
            let outcome = await outbox.outcomeAsync(for: id)
            guard !Task.isCancelled else { return }
            switch outcome {
            case .pasted(let receipt):
                await outbox.removeAsync(id)
                guard !Task.isCancelled else { return }
                status = .pasted(receipt.boardName)
                return
            case .cancelled:
                await outbox.removeAsync(id)
                guard !Task.isCancelled else { return }
                status = .cancelled
                do { try await Task.sleep(for: cancelledDisplay) } catch { return }
                if !Task.isCancelled, status == .cancelled { status = .idle }
                return
            case nil:
                let delay = Self.waitDelay(base: pollInterval, elapsed: clock.now - start, remaining: deadline - clock.now)
                do { try await Task.sleep(for: delay) } catch { return }
            }
        }
        if !Task.isCancelled, status == .waiting { status = .idle }
    }
}
