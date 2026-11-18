import Foundation
import Testing

@testable import MuralKit

@Suite("Varredura de arquivos sem cartão em Items/")
struct ItemImporterSweepTests {
    /// Uma pasta `Items/` nova com estes arquivos (conteúdo qualquer).
    private func makeItems(_ names: [String]) throws -> ItemImporter {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MuralSweep-\(UUID().uuidString)", isDirectory: true)
        let items = root.appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        for name in names {
            try Data([1, 2, 3]).write(to: items.appendingPathComponent(name))
        }
        return ItemImporter(itemsDirectory: items)
    }

    private func exists(_ name: String, in importer: ItemImporter) -> Bool {
        FileManager.default.fileExists(atPath: importer.itemsDirectory.appendingPathComponent(name).path)
    }

    /// Dois dias depois de agora: todo arquivo criado no teste já passou da idade mínima de um dia.
    private let later = Date.now.addingTimeInterval(2 * ItemImporter.orphanMinimumAge)

    @Test("Arquivo velho que nenhum cartão cita sai; o citado fica")
    func removesOldUncited() throws {
        let importer = try makeItems(["orfao.png", "citado.png"])
        defer { try? FileManager.default.removeItem(at: importer.itemsDirectory.deletingLastPathComponent()) }

        #expect(importer.sweep(keeping: ["citado.png"], now: later) == ["orfao.png"])
        #expect(!exists("orfao.png", in: importer))
        #expect(exists("citado.png", in: importer))
    }

    @Test("Arquivo com menos de um dia fica, mesmo sem cartão")
    func keepsRecent() throws {
        let importer = try makeItems(["novo.png"])
        defer { try? FileManager.default.removeItem(at: importer.itemsDirectory.deletingLastPathComponent()) }

        #expect(importer.sweep(keeping: []).isEmpty)
        #expect(exists("novo.png", in: importer))
    }

    @Test("Nome inseguro, arquivo oculto e subpasta ficam como estão")
    func ignoresUnsafeHiddenAndFolders() throws {
        let importer = try makeItems(["a..b.png", ".oculto"])
        defer { try? FileManager.default.removeItem(at: importer.itemsDirectory.deletingLastPathComponent()) }
        let folder = importer.itemsDirectory.appendingPathComponent("Pasta", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        #expect(importer.sweep(keeping: [], now: later).isEmpty)
        #expect(exists("a..b.png", in: importer))
        #expect(exists(".oculto", in: importer))
        #expect(exists("Pasta", in: importer))
    }

    @Test("A cópia provisória que sobrou de uma queda (.<UUID>.partial) sai quando passa da idade mínima; outros ocultos ficam")
    func removesOldPartialCopies() throws {
        let partial = ".\(UUID().uuidString).partial"
        let importer = try makeItems([partial, ".oculto.partial", ".oculto"])
        defer { try? FileManager.default.removeItem(at: importer.itemsDirectory.deletingLastPathComponent()) }

        #expect(importer.sweep(keeping: []).isEmpty, "a cópia de agora pode estar sendo gravada")
        #expect(exists(partial, in: importer))

        #expect(importer.sweep(keeping: [], now: later) == [partial])
        #expect(!exists(partial, in: importer))
        #expect(exists(".oculto.partial", in: importer))
        #expect(exists(".oculto", in: importer))
    }

    @Test("Sem a pasta Items/, nada acontece")
    func missingDirectoryIsNotAnError() {
        let importer = ItemImporter(
            itemsDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("MuralSweep-\(UUID().uuidString)/Items"))
        #expect(importer.sweep(keeping: [], now: later).isEmpty)
    }
}
