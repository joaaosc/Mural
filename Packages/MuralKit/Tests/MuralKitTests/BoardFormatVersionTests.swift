import Foundation
import Testing

@testable import MuralKit

@Suite("Versão do formato do mural")
struct BoardFormatVersionTests {
    // Ordem da lista: `child` dentro de `folder`; `note` e `otherFolder` soltos.
    let folder = BoardItem(kind: .folder, title: "Pasta", position: BoardPoint(x: 100, y: 100))
    let child: BoardItem
    let otherFolder = BoardItem(kind: .folder, title: "Outra pasta", position: BoardPoint(x: 400, y: 100))
    let note = BoardItem(kind: .text, title: "Nota", position: BoardPoint(x: 100, y: 400))
    let freeText = BoardFreeText(text: "Anotação", position: BoardPoint(x: 600, y: 300))
    let stroke = InkStroke(points: [BoardPoint(x: 10, y: 10), BoardPoint(x: 50, y: 80)], width: 2, color: .black, tool: .pen)
    let items: [BoardItem]
    /// Ligação da nota ao cartão de dentro da pasta, para os casos das ligações.
    let link: BoardConnector

    init() {
        child = BoardItem(kind: .sticky, title: "Dentro da pasta", parentID: folder.id)
        items = [folder, child, otherFolder, note]
        link = BoardConnector(from: note.id, to: child.id)
    }

    private func temporaryRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralFormat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// O mural como uma build antiga o gravou: lido de um JSON com `formatVersion` 0. `ink` entra para os casos da tinta e
    /// `connectors` para os das ligações.
    private func olderBoard(ink: [InkStroke] = [], connectors: [BoardConnector] = []) throws -> Board {
        let encoded = try JSONEncoder().encode(Board(items: items, freeTexts: [freeText], ink: ink, connectors: connectors))
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["formatVersion"] = 0
        let board = try JSONDecoder().decode(Board.self, from: JSONSerialization.data(withJSONObject: object))
        try #require(board.formatVersion == 0)
        return board
    }

    /// Caminho relativo → bytes de cada arquivo do pacote (as pastas entram com bytes vazios).
    private func contents(of package: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: package.path) {
            let url = package.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if isDirectory.boolValue {
                result[path + "/"] = Data()
            } else {
                result[path] = try Data(contentsOf: url)
            }
        }
        return result
    }

    // MARK: Board

    @Test("Cada alteração de fato grava a versão que o conteúdo exige")
    func effectiveMutationsStampRequiredVersion() throws {
        let extra = BoardItem(kind: .sticky, title: "Novo", position: BoardPoint(x: 300, y: 300))
        var renamed = note
        renamed.title = "Outro título"
        let mutations: [(name: String, apply: (inout Board) -> Void)] = [
            ("add", { $0.add(extra) }),
            ("update", { $0.update(renamed) }),
            ("remove", { $0.remove(id: note.id) }),
            ("move", { $0.move(id: note.id, to: BoardPoint(x: 5, y: 5)) }),
            ("setPositions", { $0.setPositions([note.id: BoardPoint(x: 9, y: 9)]) }),
            ("remove de pasta com cartões", { $0.remove(id: folder.id) }),
            ("moveIntoFolder", { $0.moveIntoFolder(id: note.id, folderID: otherFolder.id) }),
            ("moveIntoFolder de pasta em pasta", { $0.moveIntoFolder(id: otherFolder.id, folderID: folder.id) }),
            ("moveIntoFolder de cartão de uma pasta para outra", { $0.moveIntoFolder(id: child.id, folderID: otherFolder.id) }),
            ("moveToBoard", { $0.moveToBoard(id: child.id, at: BoardPoint(x: 7, y: 7)) }),
            ("placeInFolder", { $0.placeInFolder(id: child.id, at: BoardPoint(x: 0, y: 40)) }),
            ("resize de post-it", { $0.resize(id: child.id, to: BoardSize(width: 200, height: 200)) }),
            ("resizeFreeText", { $0.resizeFreeText(id: freeText.id, to: BoardSize(width: 300, height: 200)) }),
        ]
        for mutation in mutations {
            let older = try olderBoard()
            var board = older
            mutation.apply(&board)
            #expect(board.items != older.items || board.freeTexts != older.freeTexts, "\(mutation.name) não alterou o mural")
            #expect(board.formatVersion == board.requiredFormatVersion, "\(mutation.name) não gravou a versão exigida")
            #expect(board.formatVersion >= 1, "\(mutation.name) deixou a versão antiga")
        }

        // A tinta segue a mesma regra: pôr um traço sobe para 15; tirar o último volta à versão do resto do conteúdo.
        let inkMutations: [(name: String, start: [InkStroke], apply: (inout Board) -> Void, version: Int)] = [
            ("addStroke", [], { $0.addStroke(stroke) }, 15),
            ("removeStrokes do último", [stroke], { $0.removeStrokes(ids: [stroke.id]) }, 7),
            ("clearInk", [stroke], { $0.clearInk() }, 7),
        ]
        for mutation in inkMutations {
            let older = try olderBoard(ink: mutation.start)
            var board = older
            mutation.apply(&board)
            #expect(board.ink != older.ink, "\(mutation.name) não alterou a tinta")
            #expect(board.formatVersion == board.requiredFormatVersion, "\(mutation.name) não gravou a versão exigida")
            #expect(board.formatVersion == mutation.version, "\(mutation.name): o texto livre exige 7, a tinta 15")
        }

        // As ligações também: ligar sobe para a versão delas; tirar a última, inclusive apagando o cartão, volta à do resto.
        let connectorMutations: [(name: String, start: [BoardConnector], apply: (inout Board) -> Void, version: Int)] = [
            ("addConnector", [], { $0.addConnector(BoardConnector(from: note.id, to: otherFolder.id)) }, Board.connectorsFormatVersion),
            ("updateConnector", [link], { $0.updateConnector(link.reversed()) }, Board.connectorsFormatVersion),
            ("removeConnectors da última", [link], { $0.removeConnectors(ids: [link.id]) }, 7),
            ("remove do cartão da última ligação", [link], { $0.remove(id: note.id) }, 7),
        ]
        for mutation in connectorMutations {
            let older = try olderBoard(connectors: mutation.start)
            var board = older
            mutation.apply(&board)
            #expect(board.connectors != older.connectors, "\(mutation.name) não alterou as ligações")
            #expect(board.formatVersion == board.requiredFormatVersion, "\(mutation.name) não gravou a versão exigida")
            #expect(board.formatVersion == mutation.version, "\(mutation.name): o texto livre exige 7, as ligações a delas")
        }
    }

    @Test("A versão exigida vem do conteúdo: 2 com pasta dentro de pasta, 3 com link, 4 com cor, e volta sem eles")
    func requiredVersionFollowsContent() {
        #expect(Board().formatVersion == 1)
        #expect(Board(items: items).requiredFormatVersion == 1, "pasta solta com cartão dentro é da versão 1")

        var board = Board(items: items)
        let nested = board.moveIntoFolder(id: otherFolder.id, folderID: folder.id)
        #expect(nested)
        #expect(board.formatVersion == 2)
        #expect(Board(items: board.items).formatVersion == 2)

        let loose = board.moveToBoard(id: otherFolder.id, at: BoardPoint(x: 400, y: 100))
        #expect(loose)
        #expect(board.formatVersion == 1, "sem pasta aninhada, o mural volta a abrir nas builds da versão 1")

        var colored = note
        colored.colorTag = .green
        board.update(colored)
        #expect(board.formatVersion == 4, "cartão com cor exige a versão 4")
        #expect(Board(items: board.items).formatVersion == 4)

        board.update(note)
        #expect(board.formatVersion == 1, "sem cor, o mural volta a abrir nas builds da versão 1")

        board.add(BoardItem(kind: .link, title: "Apple", position: BoardPoint(x: 600, y: 100)))
        #expect(board.formatVersion == 3, "cartão de link exige a versão 3")

        board.update(colored)
        #expect(board.formatVersion == 4, "link e cor juntos exigem a versão 4")
        board.update(note)
        #expect(board.formatVersion == 3, "sem a cor, o link continua exigindo a versão 3")
    }

    @Test("Etiqueta com nome exige a versão das etiquetas, também no iCloud; sem etiqueta, o mural volta à versão de antes")
    func tagsRequireTheirVersion() {
        // A constante, e não o número, para a renumeração ao juntar com outro trabalho mudar um lugar só.
        #expect(Board.tagsFormatVersion > 15, "as etiquetas vêm depois da tinta")
        #expect(Board.tagsFormatVersion <= Board.currentFormatVersion, "a build lê as etiquetas que grava")

        var board = Board(items: items)
        #expect(board.requiredFormatVersion == 1 && board.syncFormatVersion == 1)
        var tagged = note
        tagged.tags = ["Viagem"]
        board.update(tagged)
        #expect(board.formatVersion == Board.tagsFormatVersion)
        #expect(board.requiredFormatVersion == Board.tagsFormatVersion)
        #expect(board.syncFormatVersion == Board.tagsFormatVersion, "as etiquetas sincronizam, ao contrário da tinta")

        board.update(note)
        #expect(board.formatVersion == 1, "sem etiqueta, o mural volta a abrir nas builds anteriores")
    }

    @Test("Destaque de PDF exige a versão 19, também no iCloud; sem destaque, o mural fica na versão de antes")
    func highlightsRequireVersion19() {
        #expect(Board.highlightsFormatVersion == 19)
        #expect(Board.currentFormatVersion >= Board.highlightsFormatVersion, "a build lê os destaques que grava")
        let pdf = BoardItem(kind: .pdf, title: "PDF", fileName: "a.pdf")
        var board = Board(items: [pdf, note])
        #expect(board.formatVersion == 1 && board.requiredFormatVersion == 1 && board.syncFormatVersion == 1)

        var marked = pdf
        marked.highlights = [PDFHighlight(page: 0, start: 0, length: 4, text: "algo")]
        board.update(marked)
        #expect(board.formatVersion == Board.highlightsFormatVersion)
        #expect(board.requiredFormatVersion == Board.highlightsFormatVersion)
        #expect(board.syncFormatVersion == Board.highlightsFormatVersion, "os destaques sincronizam, ao contrário da tinta")

        board.update(pdf)
        #expect(board.formatVersion == 1, "sem destaque, o mural volta a abrir nas builds anteriores")
    }

    @Test("Cartão do app Livros exige a versão 19, também no iCloud; os cartões dos outros apps ficam na 18")
    func booksAppRequiresVersion19() {
        #expect(Board.booksAppFormatVersion == 19)
        #expect(Board.currentFormatVersion >= Board.booksAppFormatVersion, "a build lê o que grava")
        let maps = BoardItem(
            kind: .appLink, title: "Lugar",
            appLink: AppLinkSnapshot(app: .maps, url: URL(string: "https://maps.apple.com/?q=x")!, title: "Lugar"))
        let books = BoardItem(
            kind: .appLink, title: "Livro",
            appLink: AppLinkSnapshot(
                app: .books, url: URL(string: "https://books.apple.com/br/book/x/id1")!, title: "Livro", book: AppLinkBook(storeID: "1")))
        var board = Board(items: [maps])
        #expect(board.formatVersion == Board.integrationsFormatVersion, "o app de Mapas segue no 18")
        board.add(books)
        #expect(board.formatVersion == Board.booksAppFormatVersion)
        #expect(board.requiredFormatVersion == Board.booksAppFormatVersion)
        #expect(board.syncFormatVersion == Board.booksAppFormatVersion)
        _ = board.remove(id: books.id)
        #expect(board.formatVersion == Board.integrationsFormatVersion, "sem o livro, volta à versão de antes")
    }

    @Test("Cartão de livro da Open Library exige a versão 22, sem elevar cartões da loja Apple Books")
    func openLibraryBookRequiresVersion22() {
        #expect(Board.openLibraryBooksFormatVersion == 22)
        #expect(Board.currentFormatVersion >= Board.openLibraryBooksFormatVersion)
        let appleBook = BoardItem(
            kind: .appLink, title: "Livro Apple",
            appLink: AppLinkSnapshot(
                app: .books, url: URL(string: "https://books.apple.com/br/book/x/id1")!, title: "Livro Apple",
                book: AppLinkBook(storeID: "1")))
        let openLibraryBook = BoardItem(
            kind: .appLink, title: "Dom Casmurro",
            appLink: AppLinkSnapshot(
                app: .books, url: URL(string: "https://openlibrary.org/works/OL1003040W")!, title: "Dom Casmurro",
                book: AppLinkBook(author: "Machado de Assis")))
        var board = Board(items: [appleBook])
        #expect(board.formatVersion == Board.booksAppFormatVersion, "Apple Books permanece na 19")
        board.add(openLibraryBook)
        #expect(board.formatVersion == Board.openLibraryBooksFormatVersion)
        #expect(board.requiredFormatVersion == Board.openLibraryBooksFormatVersion)
        #expect(board.syncFormatVersion == Board.openLibraryBooksFormatVersion)
        _ = board.remove(id: openLibraryBook.id)
        #expect(board.formatVersion == Board.booksAppFormatVersion, "removido o cartão Open Library, volta à 19")
    }

    @Test("Cartão de Mapas com AppLinkMap exige versão 23; cartões legados sem map permanecem na 18")
    func mapPlaceRequiresVersion23Conditionally() throws {
        #expect(Board.mapPlaceFormatVersion == 23)
        #expect(Board.currentFormatVersion >= Board.mapPlaceFormatVersion)
        let legacyMap = BoardItem(
            kind: .appLink, title: "Legado",
            appLink: AppLinkSnapshot(app: .maps, url: try #require(URL(string: "https://maps.apple.com/?q=x")), title: "Legado"))
        let modernMap = BoardItem(
            kind: .appLink, title: "Lugar",
            appLink: AppLinkSnapshot(
                app: .maps, url: try #require(URL(string: "https://maps.apple.com/place?place-id=I123")), title: "Lugar",
                map: AppLinkMap(origin: .applePlaceID, placeID: "I123")))
        var board = Board(items: [legacyMap])
        #expect(board.formatVersion == Board.integrationsFormatVersion, "legado sem map permanece na 18")
        board.add(modernMap)
        #expect(board.formatVersion == Board.mapPlaceFormatVersion)
        #expect(board.requiredFormatVersion == Board.mapPlaceFormatVersion)
        #expect(board.syncFormatVersion == Board.mapPlaceFormatVersion)
        _ = board.remove(id: modernMap.id)
        #expect(board.formatVersion == Board.integrationsFormatVersion)
    }

    @Test("Cartão sem etiqueta não grava a chave tags e lê a lista vazia; com etiquetas, vai e volta igual")
    func tagsAreEncodedOnlyWhenPresent() throws {
        let plainData = try JSONEncoder().encode(note)
        let plain = try #require(try JSONSerialization.jsonObject(with: plainData) as? [String: Any])
        #expect(plain["tags"] == nil)
        #expect(try JSONDecoder().decode(BoardItem.self, from: plainData).tags.isEmpty)

        var tagged = note
        tagged.tags = ["Viagem", "Cliente 001"]
        let data = try JSONEncoder().encode(tagged)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["tags"] as? [String] == ["Viagem", "Cliente 001"])
        #expect(try JSONDecoder().decode(BoardItem.self, from: data) == tagged)
    }

    @Test("Chamada sem efeito deixa o mural antigo, e a versão 0, como estavam")
    func ineffectiveCallsKeepOlderVersion() throws {
        let stranger = BoardItem(kind: .text, title: "De fora")
        let calls: [(name: String, apply: (inout Board) -> Void)] = [
            ("update de id desconhecido", { $0.update(stranger) }),
            ("remove de id desconhecido", { $0.remove(id: UUID()) }),
            ("move de cartão de pasta", { $0.move(id: child.id, to: BoardPoint(x: 5, y: 5)) }),
            ("move de id desconhecido", { $0.move(id: UUID(), to: BoardPoint(x: 5, y: 5)) }),
            ("setPositions vazio", { $0.setPositions([:]) }),
            ("setPositions na posição que já era", { $0.setPositions([note.id: note.position]) }),
            ("setPositions só de cartão de pasta e de id desconhecido", { $0.setPositions([child.id: .zero, UUID(): .zero]) }),
            ("moveIntoFolder de pasta dentro de si mesma", { $0.moveIntoFolder(id: folder.id, folderID: folder.id) }),
            ("moveIntoFolder para a pasta que já é o pai", { $0.moveIntoFolder(id: child.id, folderID: folder.id) }),
            ("moveIntoFolder para um destino que não é pasta", { $0.moveIntoFolder(id: note.id, folderID: child.id) }),
            ("moveToBoard de cartão que já está solto", { $0.moveToBoard(id: note.id, at: BoardPoint(x: 5, y: 5)) }),
            ("placeInFolder de cartão solto", { $0.placeInFolder(id: note.id, at: BoardPoint(x: 0, y: 40)) }),
            ("placeInFolder de id desconhecido", { $0.placeInFolder(id: UUID(), at: BoardPoint(x: 0, y: 40)) }),
            ("resize de cartão que não muda de tamanho", { $0.resize(id: note.id, to: BoardSize(width: 200, height: 200)) }),
            ("resize de id desconhecido", { $0.resize(id: UUID(), to: BoardSize(width: 200, height: 200)) }),
            ("resize para o padrão de um post-it sem tamanho", { $0.resize(id: child.id, to: nil) }),
            ("resizeFreeText de id desconhecido", { $0.resizeFreeText(id: UUID(), to: BoardSize(width: 300, height: 200)) }),
            ("resizeFreeText para o padrão de um texto sem tamanho", { $0.resizeFreeText(id: freeText.id, to: nil) }),
            ("resizeFreeText com o quadrado padrão", { $0.resizeFreeText(id: freeText.id, to: BoardSize(width: 240, height: 120)) }),
        ]
        for call in calls {
            let older = try olderBoard()
            var board = older
            call.apply(&board)
            #expect(board == older, "\(call.name) alterou o mural")
            #expect(board.formatVersion == 0, "\(call.name) mexeu na versão")
        }

        let inkCalls: [(name: String, apply: (inout Board) -> Void)] = [
            ("addStroke com id que já está no mural", { $0.addStroke(stroke) }),
            ("addStroke sem pontos", { $0.addStroke(InkStroke(points: [], width: 2, color: .black, tool: .pen)) }),
            ("removeStrokes de id desconhecido", { $0.removeStrokes(ids: [UUID()]) }),
            ("removeStrokes vazio", { $0.removeStrokes(ids: []) }),
        ]
        for call in inkCalls {
            let older = try olderBoard(ink: [stroke])
            var board = older
            call.apply(&board)
            #expect(board == older, "\(call.name) alterou o mural")
            #expect(board.formatVersion == 0, "\(call.name) mexeu na versão")
        }
        let olderWithoutInk = try olderBoard()
        var withoutInk = olderWithoutInk
        withoutInk.clearInk()
        #expect(withoutInk == olderWithoutInk, "clearInk sem tinta não muda nada")

        let connectorCalls: [(name: String, apply: (inout Board) -> Void)] = [
            ("addConnector de um cartão a ele mesmo", { $0.addConnector(BoardConnector(from: note.id, to: note.id)) }),
            ("addConnector de par já ligado, no mesmo sentido", { $0.addConnector(BoardConnector(from: link.from, to: link.to)) }),
            ("addConnector com ponta fora do mural", { $0.addConnector(BoardConnector(from: note.id, to: UUID())) }),
            ("addConnector com id que já está no mural", { $0.addConnector(BoardConnector(id: link.id, from: note.id, to: folder.id)) }),
            ("removeConnectors de id desconhecido", { $0.removeConnectors(ids: [UUID()]) }),
            ("removeConnectors vazio", { $0.removeConnectors(ids: []) }),
            ("updateConnector igual", { $0.updateConnector(link) }),
            ("updateConnector de id desconhecido", { $0.updateConnector(BoardConnector(from: note.id, to: folder.id)) }),
            ("remove de id desconhecido, com ligação", { $0.remove(id: UUID()) }),
        ]
        for call in connectorCalls {
            let older = try olderBoard(connectors: [link])
            var board = older
            call.apply(&board)
            #expect(board == older, "\(call.name) alterou o mural")
            #expect(board.formatVersion == 0, "\(call.name) mexeu na versão")
        }
    }

    // MARK: Repositório

    /// Grava um mural da versão pedida e devolve o repositório, o id e a pasta do pacote.
    private func repositoryHolding(version: Int, in root: URL) async throws -> (repository: BoardRepository, id: BoardID, package: URL) {
        let repository = BoardRepository(rootDirectory: root)
        let id = BoardID()
        var board = Board(items: items)
        try await repository.save(id: id, board: board, workspace: .default, manifest: BoardManifest(id: id, contentRevision: 1))
        board.formatVersion = version
        try JSONEncoder().encode(board).write(to: await repository.packageURL(for: id).appendingPathComponent("board.json"))
        return (repository, id, await repository.packageURL(for: id))
    }

    @Test("Mural de uma versão mais nova não abre, e nenhum arquivo é tocado")
    func futureBoardIsRefusedWithoutTouchingFiles() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let future = Board.currentFormatVersion + 1
        let (repository, id, package) = try await repositoryHolding(version: future, in: root)
        // Um view-state ilegível iria para a quarentena se a trava viesse depois da leitura dele.
        try Data("not-json".utf8).write(to: package.appendingPathComponent("view-state.json"))
        let before = try contents(of: package)

        await #expect(throws: BoardRepositoryError.futureBoardFormat(future)) { try await repository.load(id) }
        #expect(try contents(of: package) == before)
    }

    @Test("Uma revisão maior não substitui um arquivo futuro, mesmo com estrutura desconhecida")
    func staleWriterCannotReplaceFutureFiles() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let (repository, id, package) = try await repositoryHolding(version: 1, in: root)
        var snapshot = try #require(await repository.load(id)).snapshot
        snapshot.manifest.contentRevision += 1
        let workspace = package.appendingPathComponent("view-state.json")
        let version = BoardWorkspaceState.currentSchemaVersion + 1
        try Data("{\"schemaVersion\":\(version),\"canvas\":false}".utf8).write(to: workspace)
        let original = try contents(of: package)
        #expect(try await repository.load(id)?.workspaceStatus == .futureSchema(version: version))
        await #expect(throws: BoardRepositoryError.futureWorkspaceSchema(version)) { try await repository.save(snapshot) }
        #expect(try contents(of: package) == original)

        let future = Board.currentFormatVersion + 1
        try Data("{\"formatVersion\":\(future),\"items\":false}".utf8).write(to: package.appendingPathComponent("board.json"))
        let before = try contents(of: package)
        await #expect(throws: BoardRepositoryError.futureBoardFormat(future)) { try await repository.save(snapshot) }
        #expect(try contents(of: package) == before)
    }

    @Test("Um formato futuro não pode ser publicado nem sobrepor o legado")
    func futureWriteAndLegacyMigrationAreRefused() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = BoardRepository(rootDirectory: root)
        let id = BoardID()
        var board = Board()
        let future = Board.currentFormatVersion + 1
        board.formatVersion = future
        let error = BoardRepositoryError.futureBoardFormat(future)
        await #expect(throws: error) { try await repository.save(id: id, board: board, workspace: .default) }
        #expect(try contents(of: root).isEmpty)

        let store = BoardStore(directory: root)
        let data = try JSONEncoder().encode(board)
        try data.write(to: store.fileURL)
        let library = BoardLibrary(rootDirectory: root)
        await #expect(throws: error) { try await library.bootstrap() }
        #expect(throws: error) { try store.save(Board()) }
        #expect(try Data(contentsOf: store.fileURL) == data)
        #expect(try await library.lifecycleState()?.lifecycle == .intact)
    }

    @Test("A exportação também recusa o mural de uma versão mais nova")
    func exportRefusesFutureBoard() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = BoardLibrary(rootDirectory: root)
        let route = try await library.createNamedBoard("Do futuro")
        let id = try #require(route.id)
        let repository = try await library.repository(for: route)
        let future = Board.currentFormatVersion + 1
        var board = Board(items: items)
        board.formatVersion = future
        try JSONEncoder().encode(board).write(to: await repository.packageURL(for: id).appendingPathComponent("board.json"))
        let before = try contents(of: await repository.packageURL(for: id))

        await #expect(throws: BoardRepositoryError.futureBoardFormat(future)) { try await library.exportPackage(route) }
        #expect(try contents(of: await repository.packageURL(for: id)) == before)
        let transfers = await library.transfersDirectory
        #expect(try FileManager.default.contentsOfDirectory(atPath: transfers.path).isEmpty)
    }

    @Test("A versão atual e as anteriores abrem normalmente")
    func currentAndOlderVersionsOpen() async throws {
        for version in [0, Board.currentFormatVersion] {
            let root = try temporaryRoot()
            defer { try? FileManager.default.removeItem(at: root) }
            let (repository, id, _) = try await repositoryHolding(version: version, in: root)
            let result = try #require(await repository.load(id))
            #expect(result.snapshot.board.formatVersion == version)
            #expect(result.snapshot.board.items == items)
        }
    }

    @Test("Mural antigo só sobe de versão com uma alteração real, e a gravação seguinte passa")
    func olderBoardUpgradesWithARealEdit() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let (repository, id, _) = try await repositoryHolding(version: 0, in: root)
        let loaded = try #require(await repository.load(id)).snapshot
        let session = BoardSession(snapshot: loaded, repository: repository)

        // Sem alteração (id desconhecido): não há revisão nova nem o que gravar.
        var untouched = loaded.board
        untouched.update(BoardItem(kind: .text, title: "De fora"))
        try await session.update(board: untouched)
        #expect(await session.isDirty == false)
        _ = try await session.flush()
        #expect(try #require(await repository.load(id)).snapshot.board.formatVersion == 0)

        // Alteração real: a versão sobe junto com a revisão, e o mesmo snapshot grava de novo sem conflito.
        var edited = loaded.board
        edited.add(BoardItem(kind: .sticky, title: "Novo", position: BoardPoint(x: 300, y: 300)))
        try await session.update(board: edited)
        let saved = try await session.flush()
        let reloaded = try #require(await repository.load(id)).snapshot
        #expect(reloaded.board == edited)
        #expect(reloaded.board.formatVersion == 1, "o conteúdo continua sendo da versão 1")
        #expect(reloaded.manifest.contentRevision == loaded.manifest.contentRevision + 1)
        try await repository.save(saved)
    }

    @Test("A mensagem diz que o mural veio de uma versão mais nova e que nada foi alterado")
    func futureBoardMessage() {
        let future = Board.currentFormatVersion + 1
        #expect(
            BoardRepositoryError.futureBoardFormat(future).errorDescription
                == "Este mural foi salvo por uma versão mais nova do Buvard (formato \(future)). Nada foi alterado.")
    }
}

extension BoardRoute {
    fileprivate var id: BoardID? {
        if case .saved(let id) = self { return id }
        return nil
    }
}
