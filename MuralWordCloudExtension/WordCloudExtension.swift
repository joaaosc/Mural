import ExtensionFoundation
import Foundation
import MuralExtensions
import XPC

@main
struct WordCloudExtension: AppExtension {
    @AppExtensionPoint.Bind
    var extensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "com.joaocosta.Mural", name: "MuralCommands")
    }

    var configuration: some AppExtensionConfiguration {
        ConnectionHandler { request in
            request.accept { _ in WordCloudHandler() }
        }
    }
}

private final class WordCloudHandler: XPCPeerHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var counter = WordCounter()
    private var runID: UUID?
    private var totalBytes = 0

    func handleIncomingRequest(_ input: ExtensionRequest) -> (any Encodable)? {
        let response: ExtensionResponse = lock.withLock {
            guard input.version == 1 else { return ExtensionResponse(error: "Versão não suportada.") }
            switch input.action {
            case .commands:
                return ExtensionResponse(commands: [
                    ExtensionCommand(
                        id: "wordcloud", title: "Nuvem de Palavras", symbol: "text.word.spacing",
                        zones: [.sidebar, .menu, .menubar], capabilities: [.selection, .board, .library])
                ])
            case .begin:
                guard input.commandID == "wordcloud" else { return ExtensionResponse(error: "Comando desconhecido.") }
                counter = WordCounter()
                runID = input.runID
                totalBytes = 0
                return ExtensionResponse()
            case .append:
                guard runID == input.runID else { return ExtensionResponse(error: "Execução inválida.") }
                let bytes = input.texts.reduce(0) { $0 + $1.utf8.count }
                guard bytes <= 256 * 1_024, totalBytes <= 16 * 1_024 * 1_024 - bytes else {
                    runID = nil
                    counter = WordCounter()
                    return ExtensionResponse(error: "O texto excede o limite da extensão.")
                }
                totalBytes += bytes
                do { try counter.append(input.texts) } catch {
                    runID = nil
                    counter = WordCounter()
                    return ExtensionResponse(error: "O texto contém palavras distintas demais.")
                }
                return ExtensionResponse()
            case .finish:
                guard runID == input.runID else { return ExtensionResponse(error: "Execução inválida.") }
                runID = nil
                let words = counter.result()
                counter = WordCounter()
                return ExtensionResponse(words: words)
            case .cancel:
                if runID == input.runID {
                    runID = nil
                    counter = WordCounter()
                }
                return ExtensionResponse()
            }
        }
        return ExtensionResponse(runID: input.runID, commands: response.commands, words: response.words, error: response.error)
    }
}
