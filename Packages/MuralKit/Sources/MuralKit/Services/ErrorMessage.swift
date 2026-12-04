import CloudKit
import Foundation
import os

public protocol PortugueseLocalizedError: LocalizedError {}

public enum ErrorMessage {
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Erros")
    private static let fallback = "Não foi possível concluir esta ação. Tente novamente."

    public static func message(for error: any Error) -> String {
        let type = String(reflecting: type(of: error))
        let detail = String(describing: error)
        // Tipo, domínio e código não identificam a pessoa e deixam o registro do TestFlight útil; o detalhe pode ter caminhos.
        let nsError = error as NSError
        logger.error(
            "Erro exibido: \(type, privacy: .public) (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)): \(detail, privacy: .private)"
        )
        if let error = error as? any PortugueseLocalizedError {
            return error.errorDescription ?? fallback
        }

        logger.error("Descrição do sistema: \(error.localizedDescription, privacy: .private)")
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain:
            return message(forCocoaCode: error.code)
        case NSPOSIXErrorDomain:
            return message(forPOSIXCode: error.code)
        case NSURLErrorDomain:
            return message(forURLErrorCode: error.code)
        case CKErrorDomain:
            return message(forCKErrorCode: error.code)
        default:
            return fallback
        }
    }

    static func fixedMessage(_ message: String, logging detail: String) -> String {
        logger.error("Detalhe técnico do erro: \(detail, privacy: .private)")
        return message
    }

    private static func message(forCocoaCode code: Int) -> String {
        switch code {
        case CocoaError.Code.fileNoSuchFile.rawValue, CocoaError.Code.fileReadNoSuchFile.rawValue:
            "O arquivo não foi encontrado."
        case CocoaError.Code.fileReadNoPermission.rawValue, CocoaError.Code.fileWriteNoPermission.rawValue:
            "O Buvard não tem permissão para acessar este arquivo."
        case CocoaError.Code.fileReadCorruptFile.rawValue:
            "O arquivo está ilegível ou danificado."
        case CocoaError.Code.fileReadTooLarge.rawValue:
            "O arquivo é grande demais para ser lido."
        case CocoaError.Code.fileReadInvalidFileName.rawValue, CocoaError.Code.fileWriteInvalidFileName.rawValue:
            "O nome do arquivo não é válido."
        case CocoaError.Code.fileWriteFileExists.rawValue:
            "Já existe um arquivo com esse nome."
        case CocoaError.Code.fileWriteOutOfSpace.rawValue:
            "Não há espaço suficiente para gravar o arquivo."
        case CocoaError.Code.fileWriteVolumeReadOnly.rawValue:
            "O volume permite apenas leitura. Escolha outro local para gravar o arquivo."
        case CocoaError.Code.userCancelled.rawValue:
            "A operação foi cancelada."
        default:
            "Não foi possível acessar o arquivo."
        }
    }

    private static func message(forPOSIXCode code: Int) -> String {
        switch code {
        case Int(ENOSPC):
            "Não há espaço suficiente para gravar o arquivo."
        case Int(EACCES), Int(EPERM):
            "O Buvard não tem permissão para acessar este arquivo."
        case Int(EROFS):
            "O volume permite apenas leitura. Escolha outro local para gravar o arquivo."
        default:
            fallback
        }
    }

    private static func message(forURLErrorCode code: Int) -> String {
        switch code {
        case URLError.Code.notConnectedToInternet.rawValue, URLError.Code.networkConnectionLost.rawValue,
            URLError.Code.cannotFindHost.rawValue, URLError.Code.cannotConnectToHost.rawValue,
            URLError.Code.dnsLookupFailed.rawValue, URLError.Code.secureConnectionFailed.rawValue,
            URLError.Code.dataNotAllowed.rawValue:
            "Não foi possível acessar o conteúdo pela internet. Verifique a conexão e tente novamente."
        case URLError.Code.timedOut.rawValue:
            "A conexão demorou demais. Tente novamente."
        case URLError.Code.badURL.rawValue, URLError.Code.unsupportedURL.rawValue:
            "O endereço informado não é válido."
        case URLError.Code.cancelled.rawValue:
            "A operação foi cancelada."
        default:
            "Não foi possível concluir a operação pela internet."
        }
    }

    private static func message(forCKErrorCode code: Int) -> String {
        switch code {
        case CKError.Code.notAuthenticated.rawValue:
            "Inicie sessão no iCloud para sincronizar os murais."
        case CKError.Code.accountTemporarilyUnavailable.rawValue:
            "A conta do iCloud está temporariamente indisponível. Tente novamente."
        case CKError.Code.networkUnavailable.rawValue, CKError.Code.networkFailure.rawValue,
            CKError.Code.serverResponseLost.rawValue, CKError.Code.serviceUnavailable.rawValue,
            CKError.Code.requestRateLimited.rawValue, CKError.Code.zoneBusy.rawValue:
            "Não foi possível sincronizar agora. Verifique a conexão e tente novamente."
        case CKError.Code.quotaExceeded.rawValue:
            "O espaço disponível no iCloud foi excedido."
        case CKError.Code.permissionFailure.rawValue:
            "Você não tem permissão para acessar este mural no iCloud."
        case CKError.Code.serverRecordChanged.rawValue:
            "Este mural mudou em outro dispositivo. Atualize e tente novamente."
        case CKError.Code.operationCancelled.rawValue:
            "A operação foi cancelada."
        default:
            "Não foi possível sincronizar este mural pelo iCloud."
        }
    }
}
