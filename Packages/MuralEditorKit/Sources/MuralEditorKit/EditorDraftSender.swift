import Foundation
import OSLog
import Observation

/// Leva o texto do editor ao Mural: grava o rascunho na caixa de saída do grupo (`EditorOutbox`), abre
/// `mural://paste?draft=<id>` (quem abre é o app, `openURL`) e espera o recibo do colar para dizer onde o texto foi parar.
///
/// O recibo é procurado por sondagem leve (um arquivo a cada segundo, por até 15 minutos): a espera acaba no recibo, num envio
/// novo ou no prazo. Achado o recibo, a pasta do rascunho é apagada. O texto continua no editor depois de colar, como no editor do
/// próprio Mural.
@Observable
public final class EditorDraftSender {
    /// O que aconteceu com o último envio.
    public nonisolated enum Status: Equatable, Sendable {
        case idle
        /// O Mural abriu a galeria e a pessoa ainda não colou.
        case waiting
        /// O texto entrou no mural com este nome.
        case pasted(String)
        case failed(String)

        /// A frase da etiqueta; `nil` sem nada a dizer.
        public var message: String? {
            switch self {
            case .idle: nil
            case .waiting: "Escolha o mural na janela do Mural…"
            case .pasted(let board): "Colado em \(board)"
            case .failed(let reason): reason
            }
        }
    }

    public private(set) var status: Status = .idle

    @ObservationIgnored private let outbox: EditorOutbox?
    @ObservationIgnored private let openURL: @MainActor (URL) async throws -> Void
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let watchLimit: Duration
    @ObservationIgnored private var watch: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Envio")

    public init(
        outbox: EditorOutbox?, pollInterval: Duration = .seconds(1), watchLimit: Duration = .seconds(15 * 60),
        openURL: @escaping @MainActor (URL) async throws -> Void
    ) {
        self.outbox = outbox
        self.pollInterval = pollInterval
        self.watchLimit = watchLimit
        self.openURL = openURL
    }

    /// Envia o documento ao Mural. Um envio novo encerra a espera do anterior (o rascunho dele fica para a varredura).
    public func send(_ document: TextEditorDocument) {
        watch?.cancel()
        guard let outbox else {
            status = .failed("A pasta compartilhada com o Mural não está disponível.")
            return
        }
        let id: UUID
        do {
            id = try outbox.send(document)
        } catch {
            Self.logger.error("Rascunho não gravado: \(String(describing: error), privacy: .public)")
            status = .failed("Não foi possível preparar o texto para o Mural.")
            return
        }
        status = .waiting
        watch = Task { [weak self, openURL] in
            do {
                try await openURL(EditorOutbox.pasteURL(for: id))
            } catch {
                Self.logger.error("O Mural não abriu: \(error.localizedDescription, privacy: .public)")
                outbox.remove(id)
                self?.status = .failed("Não foi possível abrir o Mural.")
                return
            }
            await self?.waitForReceipt(id, in: outbox)
        }
    }

    /// A etiqueta de um envio já resolvido some quando a pessoa volta a escrever; a espera continua.
    public func textDidChange() {
        switch status {
        case .pasted, .failed: status = .idle
        case .idle, .waiting: break
        }
    }

    /// Espera o envio em andamento terminar (recibo, falha ou prazo). Para os testes.
    func waitUntilSettled() async {
        await watch?.value
    }

    private func waitForReceipt(_ id: UUID, in outbox: EditorOutbox) async {
        let clock = ContinuousClock()
        let deadline = clock.now + watchLimit
        while !Task.isCancelled, clock.now < deadline {
            if let receipt = outbox.receipt(for: id) {
                outbox.remove(id)
                status = .pasted(receipt.boardName)
                return
            }
            try? await Task.sleep(for: pollInterval)
        }
        if !Task.isCancelled, status == .waiting { status = .idle }
    }
}
