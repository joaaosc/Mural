import Foundation
import os

#if DEBUG
import CloudKit
#endif

public protocol PortugueseLocalizedError: LocalizedError {}

public enum ErrorMessage {
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Erros")
    private static var fallback: String {
        String(
            localized: "Não foi possível concluir esta ação. Tente novamente.", bundle: #bundle,
            comment: "Aviso genérico de erro, quando não há um motivo específico.")
    }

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
        #if DEBUG
        case CKErrorDomain:
            return message(forCKErrorCode: error.code)
        #endif
        default:
            return fallback
        }
    }

    /// O motivo específico do erro, ou `nil` quando só existe a frase genérica de `message(for:)`. Quem monta uma frase de contexto
    /// ("Não foi possível salvar o mural: …") usa só o contexto nesse caso, em vez de repetir "Não foi possível concluir esta ação".
    public static func specificMessage(for error: any Error) -> String? {
        let text = message(for: error)
        return text == fallback ? nil : text
    }

    static func fixedMessage(_ message: String, logging detail: String) -> String {
        logger.error("Detalhe técnico do erro: \(detail, privacy: .private)")
        return message
    }

    private static func message(forCocoaCode code: Int) -> String {
        switch code {
        case CocoaError.Code.fileNoSuchFile.rawValue, CocoaError.Code.fileReadNoSuchFile.rawValue:
            String(localized: "O arquivo não foi encontrado.", bundle: #bundle, comment: "Erro de arquivo: o arquivo não existe mais.")
        case CocoaError.Code.fileReadNoPermission.rawValue, CocoaError.Code.fileWriteNoPermission.rawValue:
            String(
                localized: "O Buvard não tem permissão para acessar este arquivo.", bundle: #bundle,
                comment: "Erro de acesso: o app não tem permissão para um arquivo. «Buvard» é o nome do app.")
        case CocoaError.Code.fileReadCorruptFile.rawValue:
            String(
                localized: "O arquivo está ilegível ou danificado.", bundle: #bundle,
                comment: "Erro de arquivo: o conteúdo não pôde ser lido.")
        case CocoaError.Code.fileReadTooLarge.rawValue:
            String(
                localized: "O arquivo é grande demais para ser lido.", bundle: #bundle, comment: "Erro de arquivo: tamanho acima do aceito."
            )
        case CocoaError.Code.fileReadInvalidFileName.rawValue, CocoaError.Code.fileWriteInvalidFileName.rawValue:
            String(localized: "O nome do arquivo não é válido.", bundle: #bundle, comment: "Erro de arquivo: nome recusado pelo sistema.")
        case CocoaError.Code.fileWriteFileExists.rawValue:
            String(
                localized: "Já existe um arquivo com esse nome.", bundle: #bundle,
                comment: "Erro de gravação: já há um arquivo com o nome escolhido.")
        case CocoaError.Code.fileWriteOutOfSpace.rawValue:
            String(
                localized: "Não há espaço suficiente para gravar o arquivo.", bundle: #bundle,
                comment: "Erro de gravação: o disco está cheio.")
        case CocoaError.Code.fileWriteVolumeReadOnly.rawValue:
            String(
                localized: "O volume permite apenas leitura. Escolha outro local para gravar o arquivo.", bundle: #bundle,
                comment: "Erro de gravação: o volume só permite leitura.")
        case CocoaError.Code.userCancelled.rawValue:
            String(
                localized: "A operação foi cancelada.", bundle: #bundle,
                comment: "Aviso de que uma ação foi cancelada, por quem a fez ou pelo sistema.")
        default:
            String(
                localized: "Não foi possível acessar o arquivo.", bundle: #bundle,
                comment: "Erro de arquivo genérico, sem motivo conhecido.")
        }
    }

    private static func message(forPOSIXCode code: Int) -> String {
        switch code {
        case Int(ENOSPC):
            String(
                localized: "Não há espaço suficiente para gravar o arquivo.", bundle: #bundle,
                comment: "Erro de gravação: o disco está cheio.")
        case Int(EACCES), Int(EPERM):
            String(
                localized: "O Buvard não tem permissão para acessar este arquivo.", bundle: #bundle,
                comment: "Erro de acesso: o app não tem permissão para um arquivo. «Buvard» é o nome do app.")
        case Int(EROFS):
            String(
                localized: "O volume permite apenas leitura. Escolha outro local para gravar o arquivo.", bundle: #bundle,
                comment: "Erro de gravação: o volume só permite leitura.")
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
            String(
                localized: "Não foi possível acessar o conteúdo pela internet. Verifique a conexão e tente novamente.", bundle: #bundle,
                comment: "Erro de rede: sem conexão ou servidor inacessível.")
        case URLError.Code.timedOut.rawValue:
            String(localized: "A conexão demorou demais. Tente novamente.", bundle: #bundle, comment: "Erro de rede: tempo esgotado.")
        case URLError.Code.badURL.rawValue, URLError.Code.unsupportedURL.rawValue:
            String(localized: "O endereço informado não é válido.", bundle: #bundle, comment: "Erro de rede: endereço da web inválido.")
        case URLError.Code.cancelled.rawValue:
            String(
                localized: "A operação foi cancelada.", bundle: #bundle,
                comment: "Aviso de que uma ação foi cancelada, por quem a fez ou pelo sistema.")
        default:
            String(
                localized: "Não foi possível concluir a operação pela internet.", bundle: #bundle,
                comment: "Erro de rede genérico, sem motivo conhecido.")
        }
    }

    #if DEBUG
    private static func message(forCKErrorCode code: Int) -> String {
        switch code {
        case CKError.Code.notAuthenticated.rawValue:
            String(
                localized: "Inicie sessão no iCloud para sincronizar os murais.", bundle: #bundle,
                comment: "Erro do iCloud: a pessoa não está com a conta ativa. «mural» é o quadro de cartões do app.")
        case CKError.Code.accountTemporarilyUnavailable.rawValue:
            String(
                localized: "A conta do iCloud está temporariamente indisponível. Tente novamente.", bundle: #bundle,
                comment: "Erro do iCloud: conta indisponível por enquanto.")
        case CKError.Code.networkUnavailable.rawValue, CKError.Code.networkFailure.rawValue,
            CKError.Code.serverResponseLost.rawValue, CKError.Code.serviceUnavailable.rawValue,
            CKError.Code.requestRateLimited.rawValue, CKError.Code.zoneBusy.rawValue:
            String(
                localized: "Não foi possível sincronizar agora. Verifique a conexão e tente novamente.", bundle: #bundle,
                comment: "Erro do iCloud: falha de rede ou serviço ocupado.")
        case CKError.Code.quotaExceeded.rawValue:
            String(
                localized: "O espaço disponível no iCloud foi excedido.", bundle: #bundle,
                comment: "Erro do iCloud: cota de armazenamento esgotada.")
        case CKError.Code.permissionFailure.rawValue:
            String(
                localized: "Você não tem permissão para acessar este mural no iCloud.", bundle: #bundle,
                comment: "Erro do iCloud: permissão negada num mural compartilhado. «mural» é o quadro de cartões do app.")
        case CKError.Code.serverRecordChanged.rawValue:
            String(
                localized: "Este mural mudou em outro dispositivo. Atualize e tente novamente.", bundle: #bundle,
                comment: "Erro do iCloud: conflito de versões. «mural» é o quadro de cartões do app.")
        case CKError.Code.operationCancelled.rawValue:
            String(
                localized: "A operação foi cancelada.", bundle: #bundle,
                comment: "Aviso de que uma ação foi cancelada, por quem a fez ou pelo sistema.")
        default:
            String(
                localized: "Não foi possível sincronizar este mural pelo iCloud.", bundle: #bundle,
                comment: "Erro do iCloud genérico, sem motivo conhecido. «mural» é o quadro de cartões do app.")
        }
    }
    #endif
}
