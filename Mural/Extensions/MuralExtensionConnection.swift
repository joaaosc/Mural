import ExtensionFoundation
import Foundation
import MuralExtensions
import XPC

actor MuralExtensionConnection {
    static let ownWordCloudBundleIdentifier = "com.joaocosta.Mural.WordCloudExtension"

    /// A extensão embutida do Mural (a da compra). Único ponto de decisão do app sobre "é a nossa".
    nonisolated static func isOwnWordCloud(_ identity: AppExtensionIdentity) -> Bool {
        identity.bundleIdentifier == ownWordCloudBundleIdentifier
    }

    /// O identificador de pacote é texto declarado pela própria extensão; a assinatura não. Para a extensão do Mural, o sistema
    /// confere em cada resposta que ela vem do mesmo time e com o mesmo identificador de assinatura.
    nonisolated static let ownRequirement = XPCPeerRequirement.isFromSameTeam(
        andMatchesSigningIdentifier: ownWordCloudBundleIdentifier)

    private let process: AppExtensionProcess
    private let session: XPCSession
    private let verifiesSignature: Bool

    init(identity: AppExtensionIdentity, requirement: XPCPeerRequirement? = nil) async throws {
        let requirement = requirement ?? (Self.isOwnWordCloud(identity) ? Self.ownRequirement : nil)
        let process = try await AppExtensionProcess(configuration: .init(appExtensionIdentity: identity))
        do {
            let session = try process.makeXPCSession()
            // A sessão só aceita o requisito antes de ativar; dali em diante o sistema confere cada mensagem recebida. Quem envia
            // texto começa pelo `.begin`, então nada sai antes de a primeira resposta provar a assinatura.
            if let requirement { session.setPeerRequirement(requirement) }
            try session.activate()
            self.process = process
            self.session = session
            verifiesSignature = requirement != nil
        } catch {
            process.invalidate()
            throw error
        }
    }

    func send(_ request: ExtensionRequest) async throws -> ExtensionResponse {
        let response: ExtensionResponse
        do {
            response = try await reply(to: request)
        } catch is XPCRichError where verifiesSignature {
            // Com o requisito ligado, o sistema cancela a sessão quando a resposta não vem de quem diz ser.
            throw Failure.unverifiedSignature
        }
        guard response.version == 1, response.runID == request.runID else { throw Failure.invalidResponse }
        if let message = response.error {
            guard message.utf8.count <= 1_024 else { throw Failure.invalidResponse }
            throw Failure.remote(message)
        }
        guard ExtensionValidation.commands(response.commands), ExtensionValidation.words(response.words) else {
            throw Failure.invalidResponse
        }
        if let note = response.note, note.isEmpty || note.utf8.count > 256 * 1_024 { throw Failure.invalidResponse }
        return response
    }

    private func reply(to request: ExtensionRequest) async throws -> ExtensionResponse {
        let pending = PendingReply { [session] in session.cancel(reason: "Tempo de resposta esgotado ou operação cancelada") }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.install(continuation)
                do {
                    try session.send(request) { (result: Result<ExtensionResponse, Error>) in
                        pending.resolve(result)
                    }
                } catch {
                    pending.resolve(.failure(error))
                }
                pending.startDeadline(after: .seconds(30))
            }
        } onCancel: {
            pending.expire()
        }
    }

    func close() {
        session.cancel(reason: "Execução encerrada")
        process.invalidate()
    }

    enum Failure: LocalizedError, Equatable {
        case remote(String)
        case invalidResponse
        case unverifiedSignature
        var errorDescription: String? {
            switch self {
            case .remote(let message): message
            case .invalidResponse: "A extensão devolveu uma resposta inválida."
            case .unverifiedSignature:
                "Não foi possível confirmar que esta é a Nuvem de Palavras do Mural: a assinatura da extensão não confere."
            }
        }
    }
}

nonisolated final class PendingReply: @unchecked Sendable {
    private let lock = NSLock()
    private let onExpire: @Sendable () -> Void
    private var continuation: CheckedContinuation<ExtensionResponse, Error>?
    private var result: Result<ExtensionResponse, Error>?
    private var deadline: Task<Void, Never>?

    init(onExpire: @escaping @Sendable () -> Void) { self.onExpire = onExpire }

    var isDeadlinePending: Bool { lock.withLock { deadline != nil } }

    /// O prazo é cancelado assim que a resposta resolve: sem isso, cada pedido deixava uma tarefa dormindo 30 s, e uma biblioteca
    /// grande, enviada em milhares de lotes, acumulava milhares delas.
    func startDeadline(after duration: Duration) {
        let task = Task { [weak self] in
            guard (try? await Task.sleep(for: duration)) != nil else { return }
            self?.expire()
        }
        let resolved = lock.withLock {
            guard result == nil else { return true }
            deadline = task
            return false
        }
        if resolved { task.cancel() }
    }

    func install(_ continuation: CheckedContinuation<ExtensionResponse, Error>) {
        let result: Result<ExtensionResponse, Error>? = lock.withLock {
            if let result { return result }
            self.continuation = continuation
            return nil
        }
        if let result { continuation.resume(with: result) }
    }

    @discardableResult
    func resolve(_ result: Result<ExtensionResponse, Error>) -> Bool {
        let (accepted, continuation, deadline) = lock.withLock {
            guard self.result == nil else {
                return (false, nil as CheckedContinuation<ExtensionResponse, Error>?, nil as Task<Void, Never>?)
            }
            self.result = result
            let continuation = self.continuation
            let deadline = self.deadline
            self.continuation = nil
            self.deadline = nil
            return (true, continuation, deadline)
        }
        deadline?.cancel()
        continuation?.resume(with: result)
        return accepted
    }

    func expire() {
        if resolve(.failure(CancellationError())) { onExpire() }
    }
}
