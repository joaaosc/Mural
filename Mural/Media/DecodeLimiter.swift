import Foundation

/// Limita decodificações distintas (miniaturas, formas de onda) sem bloquear threads do executor Swift: quem passa do limite espera
/// na fila, em ordem, e sair da tarefa enquanto espera tira o pedido da fila.
actor DecodeLimiter {
    private var available: Int
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    /// Quantos pedidos esperam a vez agora (para os testes).
    var waiting: Int { waiters.count }

    init(limit: Int) {
        available = max(limit, 1)
    }

    /// Espera a vez. `false` quando a tarefa foi cancelada (antes ou durante a espera): quem recebe `false` não ocupa vaga e não
    /// chama `release()`.
    func acquire() async -> Bool {
        guard !Task.isCancelled else { return false }
        guard available == 0 else {
            available -= 1
            return true
        }

        let id = UUID()
        let acquired = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiters.append((id: id, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
        guard acquired, !Task.isCancelled else {
            // Cancelada depois de receber a vaga: ela vai a quem espera, e só sobra livre se não há ninguém na fila.
            if acquired { release() }
            return false
        }
        return true
    }

    func release() {
        guard !waiters.isEmpty else {
            available += 1
            return
        }
        waiters.removeFirst().continuation.resume(returning: true)
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
    }
}
