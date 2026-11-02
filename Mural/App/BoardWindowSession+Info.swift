import Foundation
import MuralKit

extension BoardWindowSession {
    /// Quanto o pacote do mural ocupa em disco, em bytes; `nil` se o mural ainda não carregou ou a pasta não pôde ser lida.
    /// A soma percorre a pasta fora do ator principal e para quando quem pediu é cancelado (o popover fechou).
    func packageDiskSize() async -> Int64? {
        guard let domainSession else { return nil }
        let url = await domainSession.repository.packageURL(for: boardID)
        let work = Task.detached(priority: .utility) { Self.allocatedSize(of: url) }
        return await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
    }

    /// Soma o espaço que os arquivos de uma pasta ocupam (alocado, como o Finder), em qualquer nível.
    private nonisolated static func allocatedSize(of directory: URL) -> Int64? {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return nil }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
