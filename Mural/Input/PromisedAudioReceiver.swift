import Foundation
import MuralKit
import UniformTypeIdentifiers

/// Recebe áudio arrastado de apps que entregam promessa de arquivo (o Gravador não põe `public.file-url` no arrasto).
/// O `NSItemProvider` resolve a promessa ou os dados; o arquivo entregue some quando o fecho retorna, então a cópia
/// para a pasta de passagem acontece dentro dele.
enum PromisedAudioReceiver {
    /// Teto por arquivo, o mesmo critério de cautela das demais importações.
    nonisolated static let maximumFileBytes: Int64 = 2 * 1024 * 1024 * 1024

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

    /// Copia cada áudio para uma subpasta própria de `directory` e devolve as URLs. Lança no primeiro erro.
    static func stage(_ providers: [NSItemProvider], in directory: URL) async throws -> [URL] {
        var urls: [URL] = []
        for (index, provider) in providers.enumerated() {
            guard let type = audioType(of: provider) else { continue }
            let name = fileName(suggested: provider.suggestedName, type: type)
            let folder = directory.appendingPathComponent(String(index), isDirectory: true)
            let destination = folder.appendingPathComponent(name)
            try await load(provider, type: type, name: name, folder: folder, destination: destination)
            urls.append(destination)
        }
        return urls
    }

    private static func load(
        _ provider: NSItemProvider, type: UTType, name: String, folder: URL, destination: URL
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else {
                    continuation.resume(throwing: ReceiveError.failed(name))
                    return
                }
                do {
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init) ?? 0
                    guard size <= maximumFileBytes else { throw ReceiveError.tooLarge(name) }
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Cria a pasta de passagem de uma soltura.
    nonisolated static func newDirectory() throws -> URL {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Recebe, importa com `importer` e apaga a pasta de passagem. Devolve a mensagem de erro, se houve.
    static func receive(_ providers: [NSItemProvider], importer: ([URL]) async -> Void) async -> String? {
        let directory: URL
        do {
            directory = try newDirectory()
        } catch {
            return ErrorMessage.message(for: ReceiveError.stagingUnavailable)
        }
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let urls = try await stage(providers, in: directory)
            guard !urls.isEmpty else { return String(localized: "Nenhum arquivo é de áudio.") }
            await importer(urls)
            return nil
        } catch {
            return ErrorMessage.message(for: error)
        }
    }

    /// Decisão pura do delegado do mural: o áudio prometido só vale quando o arrasto não traz arquivo (o Finder usa a URL).
    nonisolated static func shouldAcceptPromisedAudio(hasAudio: Bool, hasFileURL: Bool) -> Bool {
        hasAudio && !hasFileURL
    }
}
