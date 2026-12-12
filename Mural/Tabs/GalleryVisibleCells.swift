import Foundation
import MuralKit

/// Quais células da galeria estão na tela, para pedir só as capas visíveis.
///
/// Não é observável de propósito: aparecer e sumir de células acontece a cada rolagem, e guardar isso em `@State` redesenharia
/// a galeria inteira a cada célula. Cada célula conta uma presença: ao trocar de grade para lista, o `onDisappear` da célula
/// antiga pode chegar depois do `onAppear` da nova com o mesmo id, e a contagem impede que o mural suma do conjunto.
@MainActor
final class GalleryVisibleCells {
    private var counts: [BoardID: Int] = [:]
    private var pending: Task<Void, Never>?

    isolated deinit {
        pending?.cancel()
    }

    /// Os murais com pelo menos uma célula na tela.
    var visible: Set<BoardID> { Set(counts.keys) }

    func appeared(_ id: BoardID) {
        counts[id, default: 0] += 1
    }

    func disappeared(_ id: BoardID) {
        guard let count = counts[id] else { return }
        if count <= 1 {
            counts[id] = nil
        } else {
            counts[id] = count - 1
        }
    }

    /// Roda `action` depois de uma pausa curta; um pedido novo antes disso substitui o anterior. Uma rolagem rápida faz dezenas de
    /// células aparecerem e sumirem, e só o conjunto final interessa ao serviço de capas.
    func schedule(after delay: Duration = .milliseconds(150), _ action: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.pending = nil
            action()
        }
    }

    /// Cancela o pedido que espera, quando a galeria sai da tela.
    func cancel() {
        pending?.cancel()
        pending = nil
    }
}
