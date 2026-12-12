import Foundation
import MuralKit
import Synchronization
import UniformTypeIdentifiers

/// Recebe áudio arrastado de apps que entregam promessa de arquivo (o Gravador não põe `public.file-url` no arrasto).
/// O `NSItemProvider` resolve a promessa ou os dados; o arquivo entregue some quando o fecho retorna, então a cópia
/// para a pasta de passagem acontece dentro dele.
enum PromisedAudioReceiver {
    /// Teto por arquivo, o mesmo critério de cautela das demais importações.
    nonisolated static let maximumFileBytes: Int64 = 2 * 1024 * 1024 * 1024
    /// Prazo padrão por arquivo prometido: impede que um provedor travado bloqueie a folha para sempre.
    nonisolated static let defaultTimeout: Duration = .seconds(30)

    /// Resultado da entrega e importação de áudio prometido.
    nonisolated enum ReceiveOutcome: Equatable, Sendable {
        /// Pelo menos um cartão foi criado no mural.
        case imported
        /// Cancelado antes de concluir (por exemplo, a pessoa clicou Cancelar na folha).
        case cancelled
        /// Falhou ao receber ou ao importar (`nil` quando o motivo já foi gravado no mural ou não tem detalhe próprio).
        case failed(String?)
    }

    enum ReceiveError: PortugueseLocalizedError {
        case tooLarge(String)
        case failed(String)
        case stagingUnavailable

        var errorDescription: String? {
            switch self {
            case .tooLarge(let name):
                String(localized: "A gravação “\(name)” passa de 2 GB e não foi importada.", comment: "Valor: nome do arquivo de áudio")
            case .failed(let name):
                String(localized: "Não foi possível receber a gravação “\(name)”.", comment: "Valor: nome do arquivo de áudio")
            case .stagingUnavailable:
                String(
                    localized: "Não foi possível receber a gravação.",
                    comment: "Erro ao preparar a pasta temporária para receber áudio arrastado")
            }
        }
    }

    nonisolated static let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Mural/PromisedAudioStaging", isDirectory: true)

    /// Só os provedores com tipo de áudio entram; vídeo e o resto são ignorados.
    nonisolated static func audioType(of provider: NSItemProvider) -> UTType? {
        provider.registeredTypeIdentifiers.lazy.compactMap { UTType($0) }.first { $0.conforms(to: .audio) }
    }

    /// Nome do arquivo na pasta de passagem: nome sugerido sem caminho, com a extensão do tipo.
    nonisolated static func fileName(suggested: String?, type: UTType) -> String {
        let raw = (suggested ?? "").components(separatedBy: "/").last ?? ""
        var base = (raw as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty || base.hasPrefix(".") {
            base = String(localized: "Gravação", comment: "Nome padrão de um arquivo de áudio arrastado sem nome sugerido")
        }
        // A extensão do nome sugerido vale se for de áudio (".m4a" do Gravador; o tipo genérico daria ".mp4").
        let suggestedExt = (raw as NSString).pathExtension
        let ext =
            UTType(filenameExtension: suggestedExt)?.conforms(to: .audio) == true
            ? suggestedExt : (type.preferredFilenameExtension ?? "m4a")
        return "\(base).\(ext)"
    }

    /// Copia cada áudio para uma subpasta própria de `directory` e devolve as URLs. Lança no primeiro erro ou cancelamento.
    static func stage(
        _ providers: [NSItemProvider], in directory: URL, timeout: Duration = defaultTimeout
    ) async throws -> [URL] {
        var urls: [URL] = []
        for (index, provider) in providers.enumerated() {
            try Task.checkCancellation()
            guard let type = audioType(of: provider) else { continue }
            let name = fileName(suggested: provider.suggestedName, type: type)
            let folder = directory.appendingPathComponent(String(index), isDirectory: true)
            let destination = folder.appendingPathComponent(name)
            try await load(provider, type: type, name: name, folder: folder, destination: destination, timeout: timeout)
            urls.append(destination)
        }
        return urls
    }

    /// Garante retomada única da continuação e cancelamento do `Progress` do provedor em prazo esgotado ou cancelamento da tarefa.
    /// Também preserva o resultado caso o provedor dispare o callback de forma síncrona antes de `install`.
    private nonisolated final class LoadGate: Sendable {
        private struct State: ~Copyable {
            var continuation: CheckedContinuation<Void, any Error>?
            var progress: Progress?
            var result: Result<Void, any Error>?
            var cancelProgress = false
        }

        private let state = Mutex(State())

        func install(continuation: CheckedContinuation<Void, any Error>, progress: Progress?) {
            let pending = state.withLock { s -> (Result<Void, any Error>, Bool)? in
                if let result = s.result {
                    return (result, s.cancelProgress)
                }
                s.continuation = continuation
                s.progress = progress
                return nil
            }
            if let (result, cancelProgress) = pending {
                if cancelProgress { progress?.cancel() }
                continuation.resume(with: result)
            }
        }

        func finish(with result: Result<Void, any Error>, cancelProgress: Bool = false) {
            let (continuation, progress) = state.withLock { s -> (CheckedContinuation<Void, any Error>?, Progress?) in
                guard s.result == nil else { return (nil, nil) }
                s.result = result
                s.cancelProgress = cancelProgress
                let cont = s.continuation
                let prog = s.progress
                s.continuation = nil
                s.progress = nil
                return (cont, prog)
            }
            if cancelProgress { progress?.cancel() }
            continuation?.resume(with: result)
        }
    }

    private static func load(
        _ provider: NSItemProvider, type: UTType, name: String, folder: URL, destination: URL, timeout: Duration
    ) async throws {
        try Task.checkCancellation()
        let gate = LoadGate()
        let timeoutTask = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            gate.finish(with: .failure(ReceiveError.failed(name)), cancelProgress: true)
        }
        defer { timeoutTask.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let progress = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                    guard let url else {
                        gate.finish(with: .failure(ReceiveError.failed(name)))
                        return
                    }
                    do {
                        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init) ?? 0
                        guard size <= maximumFileBytes else { throw ReceiveError.tooLarge(name) }
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: url, to: destination)
                        gate.finish(with: .success(()))
                    } catch {
                        gate.finish(with: .failure(error))
                    }
                }
                gate.install(continuation: continuation, progress: progress)
            }
        } onCancel: {
            gate.finish(with: .failure(CancellationError()), cancelProgress: true)
        }
    }

    /// Cria a pasta de passagem de uma soltura.
    nonisolated static func newDirectory() throws -> URL {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Recebe, importa com `importer` (que devolve `true` só quando ao menos um cartão foi criado) e apaga a pasta de passagem.
    static func receive(
        _ providers: [NSItemProvider], timeout: Duration = defaultTimeout, importer: ([URL]) async -> Bool
    ) async -> ReceiveOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let directory: URL
        do {
            directory = try newDirectory()
        } catch {
            return .failed(ErrorMessage.message(for: ReceiveError.stagingUnavailable))
        }
        PhotoImportCleanup.register(directory)
        defer {
            PhotoImportCleanup.unregister([directory])
            await TemporaryExports.removeInBackground([directory])
        }
        do {
            let urls = try await stage(providers, in: directory, timeout: timeout)
            guard !Task.isCancelled else { return .cancelled }
            guard !urls.isEmpty else { return .failed(String(localized: "Nenhum arquivo é de áudio.")) }
            let imported = await importer(urls)
            if imported { return .imported }
            return Task.isCancelled ? .cancelled : .failed(nil)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed(ErrorMessage.message(for: error))
        }
    }

    /// Decisão pura do delegado do mural: o áudio prometido só vale quando o arrasto não traz arquivo (o Finder usa a URL).
    nonisolated static func shouldAcceptPromisedAudio(hasAudio: Bool, hasFileURL: Bool) -> Bool {
        hasAudio && !hasFileURL
    }
}
