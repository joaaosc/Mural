import Foundation
import Testing

@testable import MuralKit

private enum BoardLibraryConcurrentResult: Sendable {
    case bootstrap(LibraryState)
    case list([BoardLibraryEntry])
}

@Suite("Biblioteca de murais")
struct BoardLibraryTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralLibrary-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Descoberta usa somente manifests e ordem determinística")
    func discoveryUsesManifests() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let first = try await library.createNamedBoard("Zeta")
        let second = try await library.createNamedBoard("Alpha")
        let boards = await library.boardsDirectory
        try Data("catálogo antigo".utf8).write(to: boards.appendingPathComponent("catalog.json"))
        try FileManager.default.createDirectory(at: boards.appendingPathComponent("sem-manifest.mural"), withIntermediateDirectories: true)
        let entries = try await library.listSaved()
        #expect(entries.map(\.route) == [second, first])
    }

    @Test("Criar B vazio não altera A")
    func createDoesNotAlterExistingBoard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let routeA = try await library.createNamedBoard("A")
        let before = try #require(await library.open(routeA))
        let routeB = try await library.createNamedBoard("B")
        let after = try #require(await library.open(routeA))
        #expect(routeA != routeB)
        #expect(after.board == before.board)
        #expect(after.workspace == before.workspace)
    }

    @Test("Renomear não altera Board nem workspace")
    func renamePreservesSnapshotData() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Antes")
        let before = try #require(await library.open(route))
        _ = try await library.rename(route, to: "Depois")
        let after = try #require(await library.open(route))
        #expect(after.board == before.board)
        #expect(after.workspace == before.workspace)
        #expect(after.manifest.name == "Depois")
    }

    @Test("Welcome mantém UUID estável entre launches")
    func welcomeIDIsStable() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = BoardLibrary(rootDirectory: directory)
        let firstState = try await first.bootstrap()
        let second = BoardLibrary(rootDirectory: directory)
        let secondState = try await second.bootstrap()
        #expect(firstState.lifecycle == .draft)
        #expect(secondState.stableWelcomeID == firstState.stableWelcomeID)
        #expect(try await second.open(.welcomeDraft(secondState.stableWelcomeID)) != nil)
    }

    @Test("Amostra dos testes de interface mantém The Cottage e Alpha intactos")
    func uiTestingSampleKeepsStableEnglishFixture() {
        let titles = Set(SampleBoard.make().items.map(\.title))
        #expect(titles.contains("The Cottage"))
        #expect(titles.contains("Alpha"))
    }

    @Test("Primeira abertura cria exemplo localizado com etiquetas")
    func firstWelcomeDraftUsesLocalizedSample() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory, initialBoard: { SampleBoard.makeLocalized() })
        let state = try await library.bootstrap()
        let draft = try #require(await library.open(.welcomeDraft(state.stableWelcomeID)))
        let rootItems = draft.board.items.filter { $0.parentID == nil }
        let note = try #require(rootItems.first { $0.kind == .text })
        let checklist = try #require(rootItems.first { $0.kind == .checklist })
        let folder = try #require(rootItems.first { $0.kind == .folder })
        let nestedNote = try #require(draft.board.items.first { $0.parentID == folder.id && $0.kind == .text })
        let nestedChecklist = try #require(draft.board.items.first { $0.parentID == folder.id && $0.kind == .checklist })

        #expect(note.title == "Ideias para o jardim")
        #expect(note.text == "Reservar espaço para as ervas, aproveitar a luz da manhã e escolher plantas que precisem de pouca água.")
        #expect(note.tags == ["Casa", "Ideias"])
        #expect(checklist.title == "Preparar a varanda")
        #expect(checklist.tags == ["Planejamento"])
        #expect(folder.title == "Casa e jardim")
        #expect(folder.tags == ["Casa", "Projeto"])
        #expect(nestedNote.title == "Plantas para a varanda")
        #expect(nestedNote.text == "Combinar ervas aromáticas com flores que atraiam polinizadores.")
        #expect(nestedChecklist.title == "Cuidar das plantas")
        #expect(nestedChecklist.tags == ["Rotina"])
        #expect(draft.board.freeTexts.isEmpty)
        #expect(draft.board.items.allSatisfy { $0.tag == nil })

        let checklistText = draft.board.items.compactMap(\.checklist).flatMap { document in
            [document.title, document.intro]
                + document.sections.flatMap { section in
                    [section.title] + section.entries.map(\.text)
                }
        }
        let cardText = draft.board.items.flatMap { item in
            [item.title] + [item.text, item.tag].compactMap { $0 } + item.tags
        }
        let sampleText = cardText + checklistText + draft.board.freeTexts.map(\.text)
        #expect(
            sampleText == [
                "Ideias para o jardim",
                "Reservar espaço para as ervas, aproveitar a luz da manhã e escolher plantas que precisem de pouca água.",
                "Casa", "Ideias",
                "Preparar a varanda", "Planejamento",
                "Casa e jardim", "Casa", "Projeto",
                "Plantas para a varanda", "Combinar ervas aromáticas com flores que atraiam polinizadores.", "Casa", "Plantas",
                "Cuidar das plantas", "Rotina",
                "Preparar a varanda", "Pequenos passos para deixar a varanda pronta para o dia a dia.", "Antes de começar",
                "Medir o espaço livre", "Observar a luz ao longo do dia", "Separar vasos e ferramentas",
                "Cuidar das plantas", "Acompanhar as plantas ajuda a manter o jardim saudável.", "Rotina",
                "Regar quando a terra estiver seca", "Retirar folhas secas", "Girar os vasos para receber luz por igual",
            ])
        #expect(sampleText.allSatisfy { !$0.localizedCaseInsensitiveContains("Lorem") })
    }

    @Test("A fábrica de -uiTesting mantém The Cottage e Alpha")
    func injectedSamplePreservesUITestingBoard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Sem `initialBoard`: é o caminho dos murais semeados pelos testes de interface (`LaunchConfiguration.seedBoards`).
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()
        let draft = try #require(await library.open(.welcomeDraft(state.stableWelcomeID)))

        #expect(draft.board.items.contains { $0.title == "The Cottage" })
        #expect(draft.board.items.contains { $0.title == "Alpha" })
    }

    @Test("Bootstrap e list concorrentes publicam Welcome uma única vez")
    func concurrentBootstrapAndListAreSingleFlight() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)

        let results = try await withThrowingTaskGroup(of: BoardLibraryConcurrentResult.self) { group in
            for index in 0..<32 {
                if index.isMultiple(of: 2) {
                    group.addTask { .bootstrap(try await library.bootstrap()) }
                } else {
                    group.addTask { .list(try await library.list()) }
                }
            }

            var results: [BoardLibraryConcurrentResult] = []
            for try await result in group {
                results.append(result)
            }
            return results
        }

        let states = results.compactMap { result -> LibraryState? in
            guard case .bootstrap(let state) = result else { return nil }
            return state
        }
        let firstState = try #require(states.first)
        #expect(states.count == 16)
        #expect(states.allSatisfy { $0.lifecycle == .draft })
        #expect(states.allSatisfy { $0.stableWelcomeID == firstState.stableWelcomeID })

        let lists = results.compactMap { result -> [BoardLibraryEntry]? in
            guard case .list(let entries) = result else { return nil }
            return entries
        }
        #expect(lists.count == 16)
        #expect(
            lists.allSatisfy { entries in
                entries.count == 1
                    && entries.first?.route == .welcomeDraft(firstState.stableWelcomeID)
            })

        let state = try #require(await library.lifecycleState())
        #expect(state.lifecycle == .draft)
        #expect(state.stableWelcomeID == firstState.stableWelcomeID)

        let package = (await library.draftsDirectory).appendingPathComponent("Welcome.mural", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: package.appendingPathComponent("manifest.json").path))
        #expect(FileManager.default.fileExists(atPath: package.appendingPathComponent("board.json").path))
        #expect(FileManager.default.fileExists(atPath: package.appendingPathComponent("view-state.json").path))
        #expect(FileManager.default.fileExists(atPath: package.appendingPathComponent("Items", isDirectory: true).path))

        let draftPackages = try FileManager.default.contentsOfDirectory(
            at: await library.draftsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "mural" }
        #expect(draftPackages.map(\.standardizedFileURL) == [package.standardizedFileURL])
    }

    @Test("Migração copia board e assets e preserva legado")
    func legacyMigrationCopiesWithoutDeletingSource() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyBoard = Board(items: [BoardItem(kind: .text, title: "Legado")])
        let legacyStore = BoardStore(directory: directory)
        try legacyStore.save(legacyBoard)
        try FileManager.default.createDirectory(at: legacyStore.itemsDirectory, withIntermediateDirectories: true)
        let asset = legacyStore.itemsDirectory.appendingPathComponent("asset.bin")
        try Data([1, 2, 3]).write(to: asset)
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()
        let draft = try #require(await library.open(.welcomeDraft(state.stableWelcomeID)))
        let persistedLegacy = try #require(try legacyStore.load())
        #expect(draft.board == persistedLegacy)
        #expect(FileManager.default.fileExists(atPath: legacyStore.fileURL.path))
        #expect(FileManager.default.fileExists(atPath: asset.path))
        #expect(
            FileManager.default.fileExists(
                atPath: (await library.draftsDirectory).appendingPathComponent("Welcome.mural/Items/asset.bin").path))
    }

    @Test("Migração interrompida retoma com uma única cópia importável, incluindo a mídia")
    func legacyBackupSurvivesRetry() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let board = Board(items: [BoardItem(kind: .image, title: "Foto", fileName: "foto.png")])
        try store.save(board)
        let original = try Data(contentsOf: store.fileURL)
        let media = Data([1, 2, 3])
        try FileManager.default.createDirectory(at: store.itemsDirectory, withIntermediateDirectories: true)
        let image = store.itemsDirectory.appendingPathComponent("foto.png")
        try media.write(to: image)

        let backups = directory.appendingPathComponent("Backups", isDirectory: true)
        try Data([0]).write(to: backups)
        let first = BoardLibrary(rootDirectory: directory)
        await #expect(throws: (any Error).self) { try await first.bootstrap() }
        #expect(try await first.lifecycleState()?.lifecycle == .intact)
        #expect(try Data(contentsOf: store.fileURL) == original)
        #expect(try Data(contentsOf: image) == media)

        try FileManager.default.removeItem(at: backups)
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()
        #expect(state.lifecycle == .draft)
        _ = try await library.bootstrap()
        let names = try FileManager.default.contentsOfDirectory(atPath: backups.path)
        #expect(names == ["Legacy-\(state.stableWelcomeID.rawValue.uuidString).mural"])
        let backup = backups.appendingPathComponent(try #require(names.first))
        let before = try contents(of: backup)
        try await library.discardWelcomeDraft()
        let route = try await library.importPackage(from: backup)
        let restored = try #require(await library.open(route))
        #expect(restored.board == (try store.load()))
        let repository = try await library.repository(for: route)
        let package = await repository.packageURL(for: restored.manifest.id)
        #expect(try Data(contentsOf: package.appendingPathComponent("Items/foto.png")) == media)
        #expect(try contents(of: backup) == before)
        #expect(try Data(contentsOf: store.fileURL) == original)
    }

    @Test("Falha de migração depois da publicação é recuperável e idempotente")
    func migrationFailureRecoversDraft() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let failing = BoardLibrary(
            rootDirectory: directory,
            faultInjection: BoardLibraryFaultInjection(points: [.afterDraftPublish])
        )
        await #expect(throws: BoardLibraryError.self) { _ = try await failing.bootstrap() }
        let recovered = BoardLibrary(rootDirectory: directory)
        let state = try await recovered.bootstrap()
        #expect(state.lifecycle == .draft)
        let next = try await recovered.bootstrap()
        #expect(next.stableWelcomeID == state.stableWelcomeID)
    }

    @Test("Promoção falha sem perder o draft e depois não faz reseed")
    func promotionFailureKeepsDraft() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = BoardLibrary(rootDirectory: directory)
        let state = try await initial.bootstrap()
        let failing = BoardLibrary(
            rootDirectory: directory,
            faultInjection: BoardLibraryFaultInjection(points: [.beforePromotionPublish])
        )
        await #expect(throws: BoardLibraryError.self) {
            _ = try await failing.promoteWelcomeDraft(name: "Promovido")
        }
        let draftAfterFailure = try #require(await failing.open(.welcomeDraft(state.stableWelcomeID)))
        #expect(draftAfterFailure.board == (try #require(await initial.open(.welcomeDraft(state.stableWelcomeID))).board))
        let promoted = try await BoardLibrary(rootDirectory: directory).promoteWelcomeDraft(name: "Promovido")
        let promotedSnapshot = try #require(await BoardLibrary(rootDirectory: directory).open(promoted))
        #expect(promotedSnapshot.manifest.name == "Promovido")
        let finalState = try #require(try await BoardLibrary(rootDirectory: directory).lifecycleState())
        #expect(finalState.lifecycle == .promoted)
        #expect(finalState.promotedBoardID != nil)
    }

    @Test("Promoção recusa nome inválido sem alterar o rascunho")
    func promotionRejectsInvalidName() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()

        await #expect(throws: BoardLibraryError.invalidName(.forbiddenCharacter("/"))) {
            _ = try await library.promoteWelcomeDraft(name: "Inválido/")
        }
        #expect(try await library.open(.welcomeDraft(state.stableWelcomeID)) != nil)
        #expect(try await library.listSaved().isEmpty)
    }

    @Test("Falha depois da publicação da promoção recupera sem duplicar")
    func promotionAfterPublishFailureRecovers() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = BoardLibrary(rootDirectory: directory)
        let state = try await initial.bootstrap()
        let failing = BoardLibrary(
            rootDirectory: directory,
            faultInjection: BoardLibraryFaultInjection(points: [.afterPromotionPublish])
        )
        await #expect(throws: BoardLibraryError.self) {
            _ = try await failing.promoteWelcomeDraft(name: "Promovido")
        }
        let recovered = BoardLibrary(rootDirectory: directory)
        let route = try await recovered.promoteWelcomeDraft(name: "Promovido")
        let finalState = try #require(try await recovered.lifecycleState())
        #expect(finalState.lifecycle == .promoted)
        #expect(finalState.promotedBoardID != nil)
        #expect(try await recovered.open(route) != nil)
        await #expect(throws: BoardLibraryError.self) {
            _ = try await recovered.open(.welcomeDraft(state.stableWelcomeID))
        }
    }

    @Test("Discard marca lifecycle antes da limpeza e não faz reseed")
    func discardDoesNotReseed() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()
        try await library.discardWelcomeDraft()
        let next = try await BoardLibrary(rootDirectory: directory).bootstrap()
        #expect(next.lifecycle == .discarded)
        #expect(next.stableWelcomeID == state.stableWelcomeID)
        await #expect(throws: BoardLibraryError.self) {
            _ = try await library.open(.welcomeDraft(state.stableWelcomeID))
        }
    }

    @Test("Falha de limpeza do descarte não reverte o lifecycle")
    func discardFailureDoesNotReseed() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = BoardLibrary(rootDirectory: directory)
        let state = try await initial.bootstrap()
        let failing = BoardLibrary(
            rootDirectory: directory,
            faultInjection: BoardLibraryFaultInjection(points: [.beforeDiscardCleanup])
        )
        await #expect(throws: BoardLibraryError.self) { try await failing.discardWelcomeDraft() }
        let recovered = BoardLibrary(rootDirectory: directory)
        let finalState = try #require(try await recovered.lifecycleState())
        #expect(finalState.lifecycle == .discarded)
        #expect(finalState.stableWelcomeID == state.stableWelcomeID)
        await #expect(throws: BoardLibraryError.self) {
            _ = try await recovered.open(.welcomeDraft(state.stableWelcomeID))
        }
    }

    @Test("Registry reutiliza sessão e recarrega depois de fechar")
    func registrySharesAndReloadsSessions() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Mural")
        let registry = BoardSessionRegistry(library: library)
        let first = try await registry.open(route)
        let second = try await registry.open(route)
        #expect(first === second)
        let id: BoardID = if case .saved(let value) = route { value } else { BoardID() }
        await registry.close(id)
        let third = try await registry.open(route)
        #expect(third !== first)
    }

    @Test("Promoção pela registry grava alterações pendentes antes de remover o rascunho")
    func registryPromotionFlushesDraftBeforeRetiringSession() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let state = try await library.bootstrap()
        let registry = BoardSessionRegistry(library: library)
        let session = try await registry.open(.welcomeDraft(state.stableWelcomeID))
        var board = await session.board
        let item = try #require(board.items.first)
        let expectedTitle = "Alteração aguardando gravação"
        board.items[0].title = expectedTitle
        try await session.update(board: board)

        let promoted = try await registry.promoteWelcomeDraft(name: "Primeiro")
        let snapshot = try #require(await library.open(promoted))

        #expect(snapshot.board.items.first(where: { $0.id == item.id })?.title == expectedTitle)
        #expect(await session.isRetired)
        #expect(await registry.session(for: state.stableWelcomeID) == nil)
    }

    @Test("Falha na promoção mantém a sessão e os donos do rascunho")
    func failedRegistryPromotionRestoresDraftSession() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(
            rootDirectory: directory,
            faultInjection: BoardLibraryFaultInjection(points: [.beforePromotionPublish]))
        let state = try await library.bootstrap()
        let registry = BoardSessionRegistry(library: library)
        let session = try await registry.acquire(.welcomeDraft(state.stableWelcomeID))
        var board = await session.board
        let firstItem = try #require(board.items.firstIndex(where: { $0.parentID == nil }))
        board.items[firstItem].title = "Rascunho editável"
        try await session.update(board: board)

        await #expect(throws: BoardLibraryError.self) {
            _ = try await registry.promoteWelcomeDraft(name: "Primeiro")
        }

        #expect(await registry.session(for: state.stableWelcomeID) === session)
        #expect(await registry.ownerCount(for: state.stableWelcomeID) == 1)
        let isRetired = await session.isRetired
        let isPromotionPending = await session.isPromotionPending
        #expect(!isRetired && !isPromotionPending)
        board.items[firstItem].title = "Ainda editável"
        try await session.update(board: board)
        try await session.flush()
    }

    @Test("Rota indisponível não cria mural vazio")
    func unavailableRouteDoesNotCreateBoard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let id = BoardID()
        await #expect(throws: BoardLibraryError.self) {
            _ = try await library.open(.saved(id))
        }
        #expect(try await library.listSaved().isEmpty)
    }

    /// Estragos que só o pacote do rascunho de exemplo sofreu.
    enum DraftDamage: CaseIterable, Sendable {
        case unreadableBoard, futureFormat, missingItems

        func apply(to package: URL) throws {
            let board = package.appendingPathComponent("board.json")
            switch self {
            case .unreadableBoard: try Data("{".utf8).write(to: board)
            case .futureFormat: try Data(#"{"formatVersion":99}"#.utf8).write(to: board)
            case .missingItems: try FileManager.default.removeItem(at: package.appendingPathComponent("Items", isDirectory: true))
            }
        }
    }

    /// Caminho relativo → bytes de cada arquivo do pacote (as pastas entram vazias).
    private func contents(of package: URL) throws -> [String: Data] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: package.path)
        return Dictionary(uniqueKeysWithValues: paths.map { ($0, (try? Data(contentsOf: package.appendingPathComponent($0))) ?? Data()) })
    }

    @Test(
        "Rascunho de exemplo danificado vira um ilegível: os salvos aparecem, criar funciona e o rascunho fica como está",
        arguments: DraftDamage.allCases)
    func damagedDraftDoesNotHideLibrary(_ damage: DraftDamage) async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        _ = try await library.createNamedBoard("Salvo")
        let state = try await library.bootstrap()
        let draft = (await library.draftsDirectory).appendingPathComponent("Welcome.mural", isDirectory: true)
        try damage.apply(to: draft)
        let before = try contents(of: draft)

        let listing = try await library.listReport()
        #expect(listing.entries.map(\.manifest.name) == ["Salvo"])
        // Com o id no nome, como os outros pacotes: o app não poda favoritos nem prévias de um mural que só não abriu.
        #expect(listing.unreadable.map(\.packageName) == ["\(state.stableWelcomeID.rawValue.uuidString).mural"])
        _ = try await library.createNamedBoard("Novo")
        #expect(try await BoardLibrary(rootDirectory: directory).listReport().entries.map(\.manifest.name) == ["Novo", "Salvo"])
        #expect(try await library.lifecycleState()?.lifecycle == .draft, "não abrir não é ter sido descartado")
        #expect(try contents(of: draft) == before)
    }

    /// `LibraryState.json` que esta build não consegue ler: estragado ou gravado por uma build mais nova.
    enum StateDamage: CaseIterable, Sendable {
        case notJSON, futureSchemaVersion, unknownLifecycle

        func damaged(_ original: Data) throws -> Data {
            guard self != .notJSON else { return Data("não é JSON".utf8) }
            guard var object = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            if self == .futureSchemaVersion {
                object["schemaVersion"] = LibraryState.currentSchemaVersion + 1
            } else {
                object["lifecycle"] = "arquivado"
            }
            return try JSONSerialization.data(withJSONObject: object)
        }
    }

    @Test(
        "LibraryState.json ilegível ou de build mais nova: os salvos aparecem, criar funciona e o arquivo não é regravado",
        arguments: StateDamage.allCases)
    func unreadableStateDoesNotHideLibrary(_ damage: StateDamage) async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        _ = try await library.createNamedBoard("Salvo")
        let welcomeID = try await library.bootstrap().stableWelcomeID
        let stateURL = await library.libraryStateURL
        let damaged = try damage.damaged(Data(contentsOf: stateURL))
        try damaged.write(to: stateURL)

        let listing = try await library.listReport()
        #expect(listing.entries.map(\.manifest.name) == ["Salvo"])
        // O app lê o id no nome (prévias) e não poda com a lista de ilegíveis cheia: o estado que ainda se lê, só de versão
        // nova, dá o id do rascunho; o que não se lê, só o nome do arquivo.
        let expected = damage == .futureSchemaVersion ? "\(welcomeID.rawValue.uuidString).mural" : "LibraryState.json"
        #expect(listing.unreadable.map(\.packageName) == [expected])
        _ = try await library.createNamedBoard("Novo")
        #expect(try await BoardLibrary(rootDirectory: directory).listReport().entries.map(\.manifest.name) == ["Novo", "Salvo"])
        #expect(try Data(contentsOf: stateURL) == damaged, "não consegui ler não é não existe")
    }
}
