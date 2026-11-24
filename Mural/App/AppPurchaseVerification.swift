import CryptoKit
import Foundation
import Observation
import StoreKit

@MainActor @Observable
final class AppPurchaseVerification {
    static let shared = AppPurchaseVerification()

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
    }

    private(set) var status: Status = .notChecked
    private(set) var isChecking = false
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
        } catch is CancellationError {
            // Cancelar a tarefa não invalida o resultado anterior.
        } catch {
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
        guard case .verified(let transaction) = result else { return .unverified }
        return evaluate(
            bundleID: transaction.bundleID, environment: transaction.environment,
            revocationDate: transaction.revocationDate, nonce: transaction.deviceVerificationNonce,
            deviceID: AppStore.deviceVerificationID, deviceVerification: transaction.deviceVerification)
    }

    static func evaluate(
        bundleID: String, environment: AppStore.Environment, revocationDate: Date?,
        nonce: UUID, deviceID: UUID?, deviceVerification: Data
    ) -> Status {
        guard bundleID == "com.joaocosta.Mural" else { return .unverified }
        guard let deviceID else { return .unavailable }
        let input = nonce.uuidString.lowercased() + deviceID.uuidString.lowercased()
        guard Data(SHA384.hash(data: Data(input.utf8))) == deviceVerification else { return .unverified }
        if revocationDate != nil { return .revoked }
        if environment == .production { return .verified }
        if environment == .sandbox { return .testing }
        #if DEBUG
        if environment == .xcode { return .testing }
        #endif
        return .unverified
    }
}
