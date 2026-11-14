import Foundation
import Testing

@testable import MuralKit

@Suite("Conteúdo gerado")
@MainActor
struct GeneratedContentTests {
    @Test("Persistência suspensa recusa o resultado e descarta seu arquivo")
    func rejectsSuspendedPersistence() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        try FileManager.default.createDirectory(at: store.itemsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        let model = BoardModel(store: store, seedIfEmpty: false)
        #expect(model.isPersistenceSuspended)
        let image = BoardItem(kind: .image, title: "Nuvem", fileName: "resultado.png")
        let file = store.itemsDirectory.appendingPathComponent("resultado.png")
        try Data([1]).write(to: file)
        let prepared = BoardModel.PreparedImport(items: [image], failures: [])
        #expect(model.commit(prepared, accompanyingText: "Frequências").isEmpty)
        #expect(model.board.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("Imagem e nota entram juntas numa alteração de conteúdo")
    func commitsTogether() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(store: BoardStore(directory: directory), seedIfEmpty: false)
        let prepared = await model.prepareData(Data([1]), fileExtension: "png", kind: .image, title: "Nuvem")
        let revision = model.boardRevision
        let created = model.commit(prepared, accompanyingText: "# Frequências\nMural: 3")
        #expect(created.count == 2)
        #expect(Set(created.map(\.kind)) == [.image, .text])
        #expect(model.boardRevision == revision + 1)
        #expect(try BoardStore(directory: directory).load()?.items.count == 2)
    }

    @Test("Nota inválida descarta o arquivo preparado sem inserir a imagem")
    func rejectsIncompleteResult() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(store: BoardStore(directory: directory), seedIfEmpty: false)
        let prepared = await model.prepareData(Data([1]), fileExtension: "png", kind: .image, title: "Nuvem")
        let file = try #require(prepared.items.first?.fileName)
        let revision = model.boardRevision
        #expect(model.commit(prepared, accompanyingText: " \n ").isEmpty)
        #expect(model.board.items.isEmpty)
        #expect(model.boardRevision == revision)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Items/\(file)").path))
    }
}
