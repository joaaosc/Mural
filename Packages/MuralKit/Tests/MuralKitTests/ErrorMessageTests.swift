import Foundation
import Testing

@testable import MuralKit

#if DEBUG
import CloudKit
#endif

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
            ErrorMessage.message(for: BoardPortablePackageError.unexpectedEntry("board.json"))
                == "O pacote está incompleto ou contém um item inesperado (board.json).")
        #expect(
            ErrorMessage.message(for: ImportError.fileNotFound(URL(fileURLWithPath: "/tmp/sumiu.png")))
                == "O arquivo “sumiu.png” não foi encontrado.")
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

    @Test("Explica volume somente leitura e erros POSIX sem revelar caminhos")
    func fileSystemErrors() {
        let cases: [(String, Int, String)] = [
            (
                NSCocoaErrorDomain, CocoaError.Code.fileWriteVolumeReadOnly.rawValue,
                "O volume permite apenas leitura. Escolha outro local para gravar o arquivo."
            ),
            (NSPOSIXErrorDomain, Int(ENOSPC), "Não há espaço suficiente para gravar o arquivo."),
            (NSPOSIXErrorDomain, Int(EACCES), "O Buvard não tem permissão para acessar este arquivo."),
            (NSPOSIXErrorDomain, Int(EPERM), "O Buvard não tem permissão para acessar este arquivo."),
            (NSPOSIXErrorDomain, Int(EROFS), "O volume permite apenas leitura. Escolha outro local para gravar o arquivo."),
        ]
        for (domain, code, expected) in cases {
            let error = bridgedError(domain: domain, code: code)
            #expect(ErrorMessage.message(for: error) == expected)
            #expect(ErrorMessage.message(for: BoardRepositoryError.fileSystem(error)) == expected)
            #expect(ErrorMessage.message(for: BoardLibraryError.fileSystem(error)) == expected)
        }
    }

    @Test("A listagem da biblioteca mantém a explicação da falta de permissão")
    func libraryPermissionError() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = BoardLibrary(rootDirectory: root)
        _ = try await library.createNamedBoard("Permissão")
        let boards = root.appendingPathComponent("Boards")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: boards.path)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: boards.path)
        await #expect {
            try await library.listSavedReport()
        } throws: { error in
            #expect(ErrorMessage.message(for: error) == "O Buvard não tem permissão para acessar este arquivo.")
            return error is BoardLibraryError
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

    #if DEBUG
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

    #endif

    @Test("Não mostra detalhes técnicos de erros IO")
    func ioDetailsStayOutOfMessage() {
        let secretPath = "/Users/joao/Library/CloudStorage/private-board/board.json"
        let message = ErrorMessage.message(for: BoardRepositoryError.io(secretPath))

        #expect(message == "Não foi possível ler ou gravar os arquivos do mural.")
        #expect(!message.contains(secretPath))
    }

    @Test("O aviso genérico não vira motivo específico")
    func specificMessageSkipsGenericFallback() {
        #expect(ErrorMessage.specificMessage(for: EnglishLocalizedError()) == nil)
        #expect(ErrorMessage.specificMessage(for: BoardRepositoryError.corruptedBoard("detalhe")) == "O conteúdo do mural está ilegível.")
    }
}
