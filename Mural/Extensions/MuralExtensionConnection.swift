import ExtensionFoundation
import Foundation
import MuralExtensions
import XPC

actor MuralExtensionConnection {
    private let process: AppExtensionProcess
    private let session: XPCSession

    init(identity: AppExtensionIdentity) async throws {
        let process = try await AppExtensionProcess(configuration: .init(appExtensionIdentity: identity))
        do {
            let session = try process.makeXPCSession()
            try session.activate()
            self.process = process
            self.session = session
        } catch {
            process.invalidate()
            throw error
        }
    }

    func send(_ request: ExtensionRequest) async throws -> ExtensionResponse {
        let pending = PendingReply(session: session)
        let response: ExtensionResponse = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending.install(continuation)
                do {
                    try session.send(request) { (result: Result<ExtensionResponse, Error>) in
                        pending.resolve(result)
                    }
                } catch {
                    pending.resolve(.failure(error))
                }
                Task {
                    try? await Task.sleep(for: .seconds(30))
                    pending.expire()
                }
            }
        } onCancel: {
            pending.expire()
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

    func close() {
        session.cancel(reason: "Execução encerrada")
        process.invalidate()
    }

    enum Failure: LocalizedError {
        case remote(String)
        case invalidResponse
        var errorDescription: String? {
            switch self {
            case .remote(let message): message
            case .invalidResponse: "A extensão devolveu uma resposta inválida."
            }
        }
    }
}

private nonisolated final class PendingReply: @unchecked Sendable {
    private let lock = NSLock()
    private let session: XPCSession
    private var continuation: CheckedContinuation<ExtensionResponse, Error>?
    private var result: Result<ExtensionResponse, Error>?

    init(session: XPCSession) { self.session = session }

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
        let (accepted, continuation) = lock.withLock {
            guard self.result == nil else { return (false, nil as CheckedContinuation<ExtensionResponse, Error>?) }
            self.result = result
            let continuation = self.continuation
            self.continuation = nil
            return (true, continuation)
        }
        continuation?.resume(with: result)
        return accepted
    }

    func expire() {
        if resolve(.failure(CancellationError())) {
            session.cancel(reason: "Tempo de resposta esgotado ou operação cancelada")
        }
    }
}
