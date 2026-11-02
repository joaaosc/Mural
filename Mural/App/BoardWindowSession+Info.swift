import Foundation
import MuralKit

extension BoardWindowSession {
    /// Quanto o pacote do mural ocupa em disco, em bytes; `nil` se o mural ainda não carregou ou a pasta não pôde ser lida.
    /// A soma percorre a pasta fora do ator principal.
    func packageDiskSize() async -> Int64? {
        guard let domainSession else { return nil }
        let url = await domainSession.repository.packageURL(for: boardID)
        return await Task.detached(priority: .utility) { Self.allocatedSize(of: url) }.value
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
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
