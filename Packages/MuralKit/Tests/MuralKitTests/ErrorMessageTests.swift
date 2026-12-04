import CloudKit
import Foundation
import Testing

@testable import MuralKit

@Suite("Mensagens de erro")
struct ErrorMessageTests {
    private struct EnglishLocalizedError: LocalizedError {
        var errorDescription: String? { "The operation failed." }
    }

    private func bridgedError(domain: String, code: Int) -> NSError {
        NSError(
            domain: domain,
            code: code,
            userInfo: [NSLocalizedDescriptionKey: "The operation failed for /Users/private/data"])
    }

    @Test("Mantém mensagens conhecidas do projeto")
    func knownProjectMessage() {
        #expect(ErrorMessage.message(for: BoardSessionError.flushInProgress) == "O mural está sendo salvo. Tente de novo em instantes.")
        #expect(ErrorMessage.message(for: BoardRepositoryError.corruptedBoard("detalhe")) == "O conteúdo do mural está ilegível.")
        #expect(
            ErrorMessage.message(for: BoardPortablePackageError.unexpectedEntry("required entry missing"))
                == "O pacote está incompleto ou contém um item inesperado.")
    }

    @Test("Não mostra a descrição em inglês de um LocalizedError arbitrário")
    func ignoresUnapprovedLocalizedError() {
        let message = ErrorMessage.message(for: EnglishLocalizedError())
        #expect(message == "Não foi possível concluir esta ação. Tente novamente.")
        #expect(!message.contains("The operation failed."))
    }

    @Test("Traduz códigos de arquivo Cocoa sem expor o detalhe do sistema")
    func cocoaFileCode() {
        let cases: [(Int, String)] = [
            (CocoaError.Code.fileNoSuchFile.rawValue, "O arquivo não foi encontrado."),
            (CocoaError.Code.fileReadNoPermission.rawValue, "O Buvard não tem permissão para acessar este arquivo."),
            (CocoaError.Code.fileReadCorruptFile.rawValue, "O arquivo está ilegível ou danificado."),
            (CocoaError.Code.fileWriteOutOfSpace.rawValue, "Não há espaço suficiente para gravar o arquivo."),
            (Int.max, "Não foi possível acessar o arquivo."),
        ]

        for (code, expected) in cases {
            #expect(ErrorMessage.message(for: bridgedError(domain: NSCocoaErrorDomain, code: code)) == expected)
        }
    }

    @Test("Traduz códigos URL de rede, tempo limite e cancelamento")
    func urlErrorCode() {
        let network = "Não foi possível acessar o conteúdo pela internet. Verifique a conexão e tente novamente."
        let cases: [(Int, String)] = [
            (URLError.Code.notConnectedToInternet.rawValue, network),
            (URLError.Code.timedOut.rawValue, "A conexão demorou demais. Tente novamente."),
            (URLError.Code.badURL.rawValue, "O endereço informado não é válido."),
            (URLError.Code.cancelled.rawValue, "A operação foi cancelada."),
            (Int.max, "Não foi possível concluir a operação pela internet."),
        ]

        for (code, expected) in cases {
            #expect(ErrorMessage.message(for: bridgedError(domain: NSURLErrorDomain, code: code)) == expected)
        }
    }

    @Test("Traduz códigos CK de conta, rede, quota e conflito")
    func cloudKitErrorCode() {
        let network = "Não foi possível sincronizar agora. Verifique a conexão e tente novamente."
        let cases: [(Int, String)] = [
            (CKError.Code.notAuthenticated.rawValue, "Inicie sessão no iCloud para sincronizar os murais."),
            (CKError.Code.networkFailure.rawValue, network),
            (CKError.Code.quotaExceeded.rawValue, "O espaço disponível no iCloud foi excedido."),
            (CKError.Code.serverRecordChanged.rawValue, "Este mural mudou em outro dispositivo. Atualize e tente novamente."),
            (CKError.Code.operationCancelled.rawValue, "A operação foi cancelada."),
            (Int.max, "Não foi possível sincronizar este mural pelo iCloud."),
        ]

        for (code, expected) in cases {
            #expect(ErrorMessage.message(for: bridgedError(domain: CKErrorDomain, code: code)) == expected)
        }
    }

    @Test("Não mostra detalhes técnicos de erros IO")
    func ioDetailsStayOutOfMessage() {
        let secretPath = "/Users/joao/Library/CloudStorage/private-board/board.json"
        let message = ErrorMessage.message(for: BoardRepositoryError.io(secretPath))

        #expect(message == "Não foi possível ler ou gravar os arquivos do mural.")
        #expect(!message.contains(secretPath))
    }
}
