import CryptoKit
import Foundation

/// Cache descartável por conteúdo. A hora de modificação registra o último uso.
public actor ImageTextCache {
    struct Key: Hashable, Sendable {
        let value: String

        init(digest: SHA256.Digest, size: Int, configuration: String, languages: [String], maxImageSide: Int) {
            var hash = SHA256()
            hash.update(data: Data(digest))
            hash.update(data: Data("\(size)|\(configuration)|\(languages.joined(separator: ","))|\(maxImageSide)".utf8))
            value = hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    private struct Entry: Codable {
        let version: Int
        let key: String
        let text: DocumentText
    }

    private let directory: URL
    private let limit: Int
    private let files = FileManager.default
    // Uma remoção pelo sistema só superestima o uso. Recontar antes de expulsar entradas.
    private var estimatedBytes: Int?

    public init(directory: URL, limit: Int = 64 * 1_024 * 1_024) {
        self.directory = directory.appendingPathComponent("v1", isDirectory: true)
        self.limit = limit
    }

    private func url(_ key: Key) -> URL { directory.appendingPathComponent(key.value + ".ocr") }

    func load(_ key: Key) -> DocumentText? {
        let file = url(key)
        guard !Task.isCancelled,
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
            values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize, size <= 128 * 1_024,
            let data = try? Data(contentsOf: file), let entry = try? JSONDecoder().decode(Entry.self, from: data),
            entry.version == 1, entry.key == key.value, entry.text.kind == .image, entry.text.segments.count <= 1,
            entry.text.textBytes <= ImageTextExtractor.maxTextBytes
        else { return nil }
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return entry.text
    }

    private func entries() throws -> [(url: URL, size: Int, date: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        return try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)).compactMap { file in
            guard file.pathExtension == "ocr" else { return nil }
            let values = try file.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize else { return nil }
            return (file, size, values.contentModificationDate ?? .distantPast)
        }
    }

    func store(_ text: DocumentText, for key: Key) {
        do {
            try Task.checkCancellation()
            let data = try JSONEncoder().encode(Entry(version: 1, key: key.value, text: text))
            guard data.count <= limit else { return }
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            let target = url(key)
            var total = (estimatedBytes ?? limit) + data.count
            if total > limit {
                let others = try entries().filter { $0.url != target }
                total = others.reduce(data.count) { $0 + $1.size }
                for entry in others.sorted(by: { $0.date < $1.date }) {
                    if total <= limit { break }
                    try Task.checkCancellation()
                    try files.removeItem(at: entry.url)
                    total -= entry.size
                }
            }
            try Task.checkCancellation()
            try data.write(to: target, options: .atomic)
            estimatedBytes = total
        } catch {
            // Sem espaço ou sem cache, o resultado ainda serve para a busca em memória.
        }
    }

    func prune(keeping keys: Set<Key>) {
        estimatedBytes = nil
        let keep = Set(keys.map { url($0).lastPathComponent })
        guard let inventory = try? entries() else { return }
        for file in inventory where !keep.contains(file.url.lastPathComponent) {
            guard !Task.isCancelled else { return }
            try? files.removeItem(at: file.url)
        }
    }
}
