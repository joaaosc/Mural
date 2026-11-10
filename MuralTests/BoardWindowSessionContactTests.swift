import CoreGraphics
import Foundation
import MuralKit
import Testing
import UniformTypeIdentifiers

@testable import Mural

@Suite("Cartões de contato numa sessão", .serialized)
@MainActor
struct BoardWindowSessionContactTests {
    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Contatos")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        try #require(session.restorationPhase == .ready)
        return session
    }

    private func temporaryDirectory() throws -> URL {
        let name = "MuralContacts-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func draft(_ given: String, _ family: String, email: String? = nil) -> ContactDraft {
        ContactDraft(
            snapshot: ContactSnapshot(
                givenName: given, familyName: family, emails: email.map { [LabeledValue(value: $0)] } ?? []))
    }

    private func undoManager(for session: BoardWindowSession) -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return undo
    }

    @Test("Escolher um contato cria o cartão, com o título pelo nome; desfazer o tira e refazer o devolve")
    func createsAndUndoes() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = undoManager(for: session)

        undo.beginUndoGrouping()
        let created = session.importContacts([draft("Ana", "Souza", email: "ana@example.com")], into: nil, animation: nil)
        undo.endUndoGrouping()
        let id = try #require(created.first)
        #expect(model.item(id: id)?.kind == .contact)
        #expect(model.item(id: id)?.title == "Ana Souza")
        #expect(model.item(id: id)?.contact?.primaryEmail == "ana@example.com")
        #expect(undo.undoActionName == "Adicionar Contato")

        undo.undo()
        #expect(model.item(id: id) == nil)
        undo.redo()
        #expect(model.item(id: id)?.title == "Ana Souza")
    }

    @Test("Vários contatos entram numa entrada de desfazer só")
    func severalContactsOneUndo() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = undoManager(for: session)

        undo.beginUndoGrouping()
        let created = session.importContacts([draft("Ana", "A"), draft("Bia", "B"), draft("Caio", "C")], into: nil, animation: nil)
        undo.endUndoGrouping()
        #expect(created.count == 3)
        #expect(undo.undoActionName == "Adicionar Contatos")
        undo.undo()
        #expect(created.allSatisfy { model.item(id: $0) == nil })
    }

    @Test("Com uma pasta aberta, o cartão nasce dentro dela e o desfazer o tira de lá")
    func insideAFolder() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = undoManager(for: session)
        let folder = model.createFolder(named: "Pessoas")

        undo.beginUndoGrouping()
        let created = session.importContacts([draft("Ana", "Souza")], into: folder.id, animation: nil)
        undo.endUndoGrouping()
        let id = try #require(created.first)
        #expect(model.item(id: id)?.parentID == folder.id)
        undo.undo()
        #expect(model.item(id: id) == nil)
        #expect(model.item(id: folder.id) != nil, "a pasta fica")
    }

    @Test("O painel de contatos pede só vCard e marca o pedido; sem -uiTesting o seletor é o de verdade")
    func beginContactImportOpensVCardPanel() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)

        session.beginContactImport(folderID: nil, anchor: nil)
        #expect(session.isImporterPresented)
        #expect(session.importContentTypes == [.vCard])
        #expect(session.importsContacts)
        #expect(session.importDestination != nil)

        session.beginFileImport()
        #expect(!session.importsContacts, "um pedido comum de arquivos desfaz a marca de contatos")
    }

    @Test("O seletor falso só existe com -uiTesting e nunca toca a agenda")
    func fakePickerOnlyInUITesting() {
        #expect(LaunchConfiguration.contactPickerSamples(arguments: ["Mural"]) == nil)
        let samples = LaunchConfiguration.contactPickerSamples(arguments: ["Mural", "-uiTesting"])
        #expect(samples?.map(\.snapshot.displayName) == ["Beatriz Almeida"])
        #expect(LaunchConfiguration.contactPickerSamples(arguments: ["Mural", "-uiTestingKeep"]) != nil)
    }

    @Test("O arquivo .vcf escolhido no painel vira cartões, um por contato")
    func importsFromVCardFile() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = undoManager(for: session)
        let file = directory.appendingPathComponent("pessoas.vcf")
        let vcard = """
            BEGIN:VCARD
            VERSION:3.0
            N:Souza;Ana;;;
            FN:Ana Souza
            EMAIL;TYPE=WORK:ana@example.com
            END:VCARD
            BEGIN:VCARD
            VERSION:3.0
            N:Lima;Bruno;;;
            FN:Bruno Lima
            TEL;TYPE=CELL:+55 21 99999-0000
            END:VCARD

            """
        try Data(vcard.utf8).write(to: file)

        session.beginContactImport(folderID: nil, anchor: nil)
        undo.beginUndoGrouping()
        await session.importFiles(from: [file])
        undo.endUndoGrouping()

        let titles = model.board.items.filter { $0.kind == .contact }.map(\.title).sorted()
        #expect(titles == ["Ana Souza", "Bruno Lima"])
        #expect(!session.importsContacts, "a marca é consumida")
        #expect(undo.undoActionName == "Adicionar Contatos")
    }

    @Test("Arquivo que não é um vCard legível avisa e não cria cartão")
    func unreadableFileReportsError() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let file = directory.appendingPathComponent("nada.vcf")
        try Data("isto não é um cartão".utf8).write(to: file)

        session.beginContactImport(folderID: nil, anchor: nil)
        await session.importFiles(from: [file])

        #expect(model.board.items.filter { $0.kind == .contact }.isEmpty)
        #expect(model.lastError == "Os arquivos escolhidos não têm nenhum contato legível.")
    }

    @Test("Mural só para ver recusa a criação e não registra desfazer")
    func readOnlyRefuses() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = undoManager(for: session)
        model.isReadOnly = true

        undo.beginUndoGrouping()
        let created = session.importContacts([draft("Ana", "Souza")], into: nil, animation: nil)
        undo.endUndoGrouping()
        #expect(created.isEmpty)
        #expect(model.board.items.filter { $0.kind == .contact }.isEmpty)
        #expect(undo.undoActionName != "Adicionar Contato", "nada foi registrado no desfazer")
    }
}
