import ExtensionFoundation
import Foundation
import MuralExtensions
import XPC

/// Extensão de exemplo para o Mural: conta textos, palavras e caracteres do que a pessoa autorizar em cada execução.
/// Roda em processo próprio, com App Sandbox e segurança reforçada, e só fala com o Mural pela sessão XPC.
@main
struct TextStatsExtension: AppExtension {
    // Liga a extensão ao ponto que o Mural declara. O sistema só a entrega ao Mural depois de a pessoa aprovar.
    @AppExtensionPoint.Bind
    var extensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(host: "com.joaocosta.Mural", name: "MuralCommands")
    }

    var configuration: some AppExtensionConfiguration {
        // Cada sessão ganha um manipulador novo: o estado de uma execução nunca passa para outra.
        ConnectionHandler { request in
            request.accept { _ in TextStatsHandler() }
        }
    }
}

/// Responde ao contrato do Mural (`MuralExtensions`). O texto chega em lotes (`append`) entre `begin` e `finish`.
private final class TextStatsHandler: XPCPeerHandler, @unchecked Sendable {
    // As mensagens podem chegar em filas diferentes: o estado só muda com a trava.
    private let lock = NSLock()
    private var runID: UUID?
    private var texts = 0
    private var words = 0
    private var characters = 0

    func handleIncomingRequest(_ request: ExtensionRequest) -> (any Encodable)? {
        lock.withLock { respond(to: request) }
    }

    private func respond(to request: ExtensionRequest) -> ExtensionResponse {
        // Toda resposta repete o `runID` do pedido: o Mural recusa a que não repetir.
        guard request.version == 1 else { return ExtensionResponse(runID: request.runID, error: "Versão não suportada.") }
        switch request.action {
        case .commands:
            let command = ExtensionCommand(
                id: "textstats", title: "Estatísticas do Texto", symbol: "textformat.123", zones: [.menu],
                capabilities: [.selection, .board])
            return ExtensionResponse(runID: request.runID, commands: [command])
        case .begin:
            guard request.commandID == "textstats" else {
                return ExtensionResponse(runID: request.runID, error: "Comando desconhecido.")
            }
            runID = request.runID
            (texts, words, characters) = (0, 0, 0)
            return ExtensionResponse(runID: request.runID)
        case .append:
            guard runID == request.runID else { return ExtensionResponse(runID: request.runID, error: "Execução inválida.") }
            for text in request.texts {
                texts += 1
                characters += text.count
                text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
                    self.words += 1
                }
            }
            return ExtensionResponse(runID: request.runID)
        case .finish:
            guard runID == request.runID else { return ExtensionResponse(runID: request.runID, error: "Execução inválida.") }
            runID = nil
            // `note` vira uma nota nova no mural quando a pessoa escolhe guardar o resultado.
            return ExtensionResponse(
                runID: request.runID, note: "Textos: \(texts)\nPalavras: \(words)\nCaracteres: \(characters)")
        case .cancel:
            if runID == request.runID { runID = nil }
            return ExtensionResponse(runID: request.runID)
        }
    }
}
