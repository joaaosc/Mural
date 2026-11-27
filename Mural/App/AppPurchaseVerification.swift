import Foundation
import OSLog
import Observation
import StoreKit

@MainActor @Observable
final class AppPurchaseVerification {
    static let shared = AppPurchaseVerification()
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Compra")

    enum Status: Equatable {
        case notChecked, verified, testing, unverified, revoked, unavailable

        var message: String {
            switch self {
            case .notChecked: "A compra ainda não foi verificada."
            case .verified: "Compra verificada pela App Store."
            case .testing: "Instalação verificada no ambiente de testes da Apple."
            case .unverified: "Não foi possível validar a compra desta instalação."
            case .revoked: "A App Store informou que a compra foi revogada."
            case .unavailable: "A verificação está indisponível. Confira sua conexão e sua conta na App Store."
            }
        }

        /// Só a compra não validada ou reembolsada pede a atenção da pessoa; os demais estados não aparecem nos Ajustes.
        var needsAttention: Bool { self == .unverified || self == .revoked }
    }

    /// Nos testes de interface a consulta real não roda: `-uiTestingPurchaseUnverified` começa o estado em "não validada" para
    /// conferir a seção dos Ajustes.
    private(set) var status: Status = LaunchConfiguration.showsUnverifiedPurchase ? .unverified : .notChecked
    private(set) var isChecking = false
    /// A compra já pediu atenção nesta execução: a seção dos Ajustes fica à mostra até o app fechar, e uma consulta seguinte sem
    /// rede (`unavailable`) não a tira da tela. Com a compra verificada depois, ela mostra "Compra verificada pela App Store.".
    private(set) var hasNeededAttention = LaunchConfiguration.showsUnverifiedPurchase
    @ObservationIgnored private let read: (Bool) async throws -> Status

    init(read: @escaping (Bool) async throws -> Status = AppPurchaseVerification.readStore) {
        self.read = read
    }

    func check(refresh: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let result = try await read(refresh)
            try Task.checkCancellation()
            status = result
            if result.needsAttention { hasNeededAttention = true }
        } catch is CancellationError {
            // Cancelar a tarefa não invalida o resultado anterior.
        } catch StoreKitError.userCancelled {
            // Quem cancela o pedido de senha da App Store não deu resposta nenhuma: o estado anterior continua valendo.
        } catch {
            Self.logger.error("Verificação da compra indisponível: \(String(describing: error), privacy: .public)")
            status = .unavailable
        }
    }

    private static func readStore(refresh: Bool) async throws -> Status {
        let result: VerificationResult<AppTransaction>
        if refresh {
            result = try await AppTransaction.refresh()
        } else {
            result = try await AppTransaction.shared
        }
        // `.verified` já é a conferência da App Store (assinatura da transação); repetir à mão a prova do aparelho só criaria
        // um jeito de uma compra legítima ser tratada como inválida.
        guard case .verified(let transaction) = result else { return .unverified }
        return evaluate(
            bundleID: transaction.bundleID, environment: transaction.environment, revocationDate: transaction.revocationDate)
    }

    static func evaluate(bundleID: String, environment: AppStore.Environment, revocationDate: Date?) -> Status {
        guard bundleID == "com.joaocosta.Mural" else { return .unverified }
        if revocationDate != nil { return .revoked }
        if environment == .production { return .verified }
        if environment == .sandbox { return .testing }
        #if DEBUG
        if environment == .xcode { return .testing }
        #endif
        return .unverified
    }
}
