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
    private let interruption: InterruptionWatch

    init(identity: AppExtensionIdentity, requirement: XPCPeerRequirement? = nil) async throws {
        let requirement = requirement ?? (Self.isOwnWordCloud(identity) ? Self.ownRequirement : nil)
        let interruption = InterruptionWatch()
        let process = try await Self.openProcess(identity, interruption: interruption)
        self.interruption = interruption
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
        } catch is CancellationError {
            // O prazo e o cancelamento resolvem a espera do mesmo jeito; quem pediu o cancelamento é a tarefa.
            throw Task.isCancelled ? Failure.cancelled : Failure.timedOut
        }
        guard response.version == 1, response.runID == request.runID else { throw Failure.invalidResponse }
        if let message = response.error {
            guard ExtensionValidation.message(message) else { throw Failure.invalidResponse }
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
        interruption.watch(pending)
        defer { interruption.forget(pending) }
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

    /// O sistema pode demorar a entregar o processo: a espera dura no máximo 15 s, e um processo que chegue depois é fechado.
    private static func openProcess(
        _ identity: AppExtensionIdentity, interruption: InterruptionWatch
    ) async throws -> AppExtensionProcess {
        let race = OpeningRace()
        return try await withCheckedThrowingContinuation { continuation in
            race.install(continuation)
            let deadline = Task {
                guard (try? await Task.sleep(for: .seconds(15))) != nil else { return }
                race.finish(.failure(Failure.timedOut))
            }
            Task {
                do {
                    let process = try await AppExtensionProcess(
                        configuration: .init(appExtensionIdentity: identity, onInterruption: { interruption.interrupt() }))
                    if !race.finish(.success(OpeningRace.Box(process: process))) { process.invalidate() }
                } catch {
                    race.finish(.failure(error))
                }
                deadline.cancel()
            }
        }.process
    }

    func close() {
        session.cancel(reason: "Execução encerrada")
        process.invalidate()
    }

    enum Failure: LocalizedError, Equatable {
        case remote(String)
        case invalidResponse
        case unverifiedSignature
        case interrupted
        case timedOut
        case cancelled
        var errorDescription: String? {
            switch self {
            case .interrupted: "A extensão parou de funcionar no meio da execução."
            case .timedOut: "A extensão não respondeu a tempo."
            case .cancelled: "Execução cancelada."
            case .remote(let message): message
            case .invalidResponse: "A extensão devolveu uma resposta inválida."
            case .unverifiedSignature:
                "Não foi possível confirmar que esta é a Nuvem de Palavras do Mural: a assinatura da extensão não confere."
            }
        }
    }
}

/// Processo que morre no meio de um pedido: as respostas pendentes falham na hora, sem esperar o prazo de 30 s.
nonisolated final class InterruptionWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var interrupted = false
    private var pending: [ObjectIdentifier: PendingReply] = [:]

    func interrupt() {
        let replies = lock.withLock {
            interrupted = true
            defer { pending = [:] }
            return Array(pending.values)
        }
        for reply in replies { reply.resolve(.failure(MuralExtensionConnection.Failure.interrupted)) }
    }

    func watch(_ reply: PendingReply) {
        let alreadyInterrupted = lock.withLock {
            if !interrupted { pending[ObjectIdentifier(reply)] = reply }
            return interrupted
        }
        if alreadyInterrupted { reply.resolve(.failure(MuralExtensionConnection.Failure.interrupted)) }
    }

    func forget(_ reply: PendingReply) {
        _ = lock.withLock { pending.removeValue(forKey: ObjectIdentifier(reply)) }
    }
}

/// Corrida entre a abertura do processo e o prazo: quem chega primeiro resolve a espera.
nonisolated final class OpeningRace: @unchecked Sendable {
    struct Box: @unchecked Sendable { let process: AppExtensionProcess }

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Box, Error>?
    private var finished = false

    func install(_ continuation: CheckedContinuation<Box, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    /// Falso quando a corrida já tinha terminado: o processo que chegou tarde precisa ser fechado por quem chamou.
    @discardableResult
    func finish(_ result: Result<Box, Error>) -> Bool {
        let continuation: CheckedContinuation<Box, Error>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
        return continuation != nil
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
