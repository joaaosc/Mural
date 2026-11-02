import Foundation
import Testing

@testable import Mural

/// A varredura das pastas de exportação esquecidas na pasta temporária.
@Suite("Varredura das exportações temporárias")
struct TemporaryExportsTests {
    private func makeRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Varredura-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Apaga só as pastas MuralExport- e MuralShare- com mais de uma hora")
    func removesOnlyOldExportFolders() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        func folder(_ name: String) throws -> URL {
            let url = root.appendingPathComponent(name, isDirectory: true)
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        let export = try folder("MuralExport-A")
        let share = try folder("MuralShare-B")
        let other = try folder("Outra-C")

        // Uma hora e meia depois: tudo que o app criou é "antigo".
        let later = Date.now.addingTimeInterval(90 * 60)
        #expect(TemporaryExports.sweep(in: root, now: later) == 2)

        #expect(!manager.fileExists(atPath: export.path))
        #expect(!manager.fileExists(atPath: share.path))
        #expect(manager.fileExists(atPath: other.path))
    }

    @Test("Uma pasta recente fica")
    func keepsRecentFolders() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let recent = root.appendingPathComponent("MuralExport-NOVA", isDirectory: true)
        try FileManager.default.createDirectory(at: recent, withIntermediateDirectories: true)

        #expect(TemporaryExports.sweep(in: root) == 0)
        #expect(FileManager.default.fileExists(atPath: recent.path))
    }
}
