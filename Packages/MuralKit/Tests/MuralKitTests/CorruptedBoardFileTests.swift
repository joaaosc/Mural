import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MuralKit

/// Um mural com um cartão de cada tipo (e os recursos que mexem no formato: pasta dentro de pasta, etiquetas, cor, anexos de nota,
/// destaques de PDF, tamanho, tinta, ligação, texto livre), mais os arquivos que os cartões citam. Serve aos testes de arquivo
/// corrompido e de ida e volta do formato.
///
/// O `switch` de `sample(for:)` é exaustivo de propósito: um tipo de cartão novo não compila até ganhar o seu exemplo aqui, e
/// com isso passa a ser coberto por todos os testes que usam este mural.
enum EveryKindBoard {
    static let reference = Date(timeIntervalSinceReferenceDate: 700_000_000)

    /// Os kinds cobertos, na ordem do `switch` de `sample(for:)`.
    static let kinds: [ItemKind] = [
        .image, .video, .audio, .text, .pdf, .book, .checklist, .sticky, .link, .reminder, .music, .contact, .fileReference, .appLink,
        .table, .plot, .folder,
    ]

    static func pngData() -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    /// O que o `ImageInspector` lê do PNG de exemplo: o mesmo que a importação grava, para o mural sair da ida e volta igual.
    static let pngMetadata: ImageMetadata? = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralF03-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try? pngData().write(to: url)
        return ImageInspector.inspect(url)
    }()

    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
    }

    /// O cartão de exemplo de cada tipo. `file` é o nome do arquivo que o tipo guarda (quando guarda).
    static func sample(for kind: ItemKind, number: Int, parentID: UUID? = nil) -> BoardItem {
        let position = BoardPoint(x: Double(number % 5) * 264 + 80, y: Double(number / 5) * 264 + 80)
        let uuid = id(number)
        func file(_ ext: String) -> String { "\(uuid.uuidString).\(ext)" }
        switch kind {
        case .image:
            return BoardItem(
                id: uuid, kind: kind, title: "Foto", createdAt: reference, parentID: parentID, position: position,
                fileName: file("png"), caption: "Legenda da foto",
                imageMetadata: pngMetadata,
                size: BoardSize(width: 240, height: 180), titleSetByUser: true)
        case .video:
            return BoardItem(
                id: uuid, kind: kind, title: "Vídeo", createdAt: reference, parentID: parentID, position: position, fileName: file("mov"))
        case .audio:
            return BoardItem(
                id: uuid, kind: kind, title: "Áudio", createdAt: reference, parentID: parentID, position: position, fileName: file("m4a"))
        case .text:
            let text = "Uma nota. Com duas frases.\n\n- item\n\n![](\(file("png")))\n"
            return BoardItem(
                id: uuid, kind: kind, title: "Nota", createdAt: reference, parentID: parentID, position: position, text: text,
                keySentences: KeySentenceRecord(source: text, choices: [:], failures: [:]), colorTag: .blue, tags: ["viagem", "casa"],
                attachments: [NoteAttachment(fileName: file("png"), pixelWidth: 2, pixelHeight: 2)])
        case .pdf:
            return BoardItem(
                id: uuid, kind: kind, title: "PDF", createdAt: reference, parentID: parentID, position: position, fileName: file("pdf"),
                highlights: [PDFHighlight(id: id(900 + number), page: 0, start: 0, length: 5, createdAt: reference, text: "Texto")])
        case .book:
            return BoardItem(
                id: uuid, kind: kind, title: "Livro", createdAt: reference, parentID: parentID, position: position, fileName: file("epub"))
        case .checklist:
            let list = ChecklistDocument(
                title: "Lista", intro: "Abertura da lista.",
                sections: [
                    ChecklistSection(id: id(800 + number), title: "Seção", entries: [ChecklistEntry(id: id(700 + number), text: "Item")])
                ])
            return BoardItem(
                id: uuid, kind: kind, title: "Lista", createdAt: reference, parentID: parentID, position: position, checklist: list)
        case .sticky:
            return BoardItem(
                id: uuid, kind: kind, title: "Post-it", createdAt: reference, parentID: parentID, position: position,
                text: "Lembrar do leite", stickyColor: .pink)
        case .link:
            return BoardItem(
                id: uuid, kind: kind, title: "Link", createdAt: reference, parentID: parentID, position: position,
                link: LinkInfo(url: URL(string: "https://example.com/pagina")!, summary: "Resumo"))
        case .reminder:
            return BoardItem(
                id: uuid, kind: kind, title: "Lembrete", createdAt: reference, parentID: parentID, position: position,
                reminder: ReminderSnapshot(
                    identifier: "lembrete-1", title: "Lembrete", dueDate: reference, dueHasTime: true, priority: 1, listTitle: "Casa",
                    listColorHex: "#FF9500"))
        case .music:
            return BoardItem(
                id: uuid, kind: kind, title: "Álbum", createdAt: reference, parentID: parentID, position: position,
                music: MusicSnapshot(kind: .album, title: "Álbum", subtitle: "Artista", trackCount: 5))
        case .contact:
            return BoardItem(
                id: uuid, kind: kind, title: "Marina Lopes", createdAt: reference, parentID: parentID, position: position,
                contact: ContactSnapshot(givenName: "Marina", familyName: "Lopes", organization: "Ateliê"))
        case .fileReference:
            return BoardItem(
                id: uuid, kind: kind, title: "Planta.pdf", createdAt: reference, parentID: parentID, position: position,
                fileReference: FileReferenceInfo(
                    displayName: "Planta.pdf", byteCount: 2_400_000, typeIdentifier: "com.adobe.pdf", path: "/Users/exemplo/Planta.pdf"))
        case .appLink:
            let draft = AppLinkClassifier.classify(URL(string: "https://maps.apple.com/place?coordinate=-22.9519,-43.2105&name=Cristo")!)!
            return BoardItem(
                id: uuid, kind: kind, title: draft.snapshot.title, createdAt: reference, parentID: parentID, position: position,
                appLink: draft.snapshot)
        case .folder:
            return BoardItem(
                id: uuid, kind: kind, title: "Pasta", createdAt: reference, parentID: parentID, position: position, tag: "ETIQUETA")
        case .table:
            return BoardItem(
                id: uuid, kind: kind, title: "Vendas", createdAt: reference, parentID: parentID, position: position,
                table: TableSnapshot(
                    columns: [.init(name: "Mês"), .init(name: "Valor", kind: .number, format: .init(decimals: 2))],
                    rows: [[.text("Janeiro"), .number(1234.56)], [.date(reference), .empty]],
                    chart: .init(kind: .bar, category: 0, values: [1]), showsChart: true))
        case .plot:
            return BoardItem(
                id: uuid, kind: kind, title: "Onda", createdAt: reference, parentID: parentID, position: position,
                plot: PlotSnapshot(expressions: ["a*sin(b*x)", "1/x"], vertical: .init(minimum: -2, maximum: 2)))
        }
    }

    /// O mural e os arquivos (nome em `Items/` e conteúdo) que os cartões citam.
    static func make() -> (board: Board, assets: [String: Data]) {
        var items: [BoardItem] = []
        for (number, kind) in kinds.enumerated() { items.append(sample(for: kind, number: number)) }
        // Pasta dentro de pasta, com um cartão dentro (formato 2) e a posição dentro da pasta (formato 9).
        let outer = items[items.count - 1]
        var inner = sample(for: .folder, number: 40, parentID: outer.id)
        inner.title = "Pasta interna"
        var child = sample(for: .sticky, number: 41, parentID: inner.id)
        child.folderPosition = BoardPoint(x: 12, y: 34)
        items += [inner, child]

        var assets: [String: Data] = [:]
        for item in items {
            if let name = item.fileName { assets[name] = item.kind == .image ? pngData() : Data("conteúdo de \(item.kind)".utf8) }
            for attachment in item.attachments ?? [] where !attachment.isCard { assets[attachment.fileName] = pngData() }
        }
        let first = items[0].id
        let second = items[7].id
        let board = Board(
            items: items,
            freeTexts: [BoardFreeText(id: id(500), text: "Texto livre", position: BoardPoint(x: 30, y: 40), createdAt: reference)],
            ink: [
                InkStroke(
                    id: id(600), points: [BoardPoint(x: 1, y: 1), BoardPoint(x: 20, y: 30)], width: 2, color: .black, tool: .pen,
                    createdAt: reference)
            ],
            connectors: [BoardConnector(id: id(650), from: first, to: second, createdAt: reference)])
        return (board, assets)
    }
}

/// Uma biblioteca numa pasta temporária (nunca a biblioteca real da pessoa), com a ajuda de gravar murais completos nela.
struct LibraryFixture {
    let root: URL
    let library: BoardLibrary

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("MuralF03-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        library = BoardLibrary(rootDirectory: root)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    static func id(of route: BoardRoute) -> BoardID? {
        switch route {
        case .saved(let id), .welcomeDraft(let id): id
        case .library: nil
        }
    }

    /// Cria o mural na biblioteca com `board`, o estado de visualização e os arquivos em `Items/`.
    @discardableResult
    func add(
        name: String, board: Board, assets: [String: Data], workspace: BoardWorkspaceState = BoardWorkspaceState()
    ) async throws -> BoardRoute {
        let route = try await library.createNamedBoard(name)
        let id = try #require(Self.id(of: route))
        let repository = try await library.repository(for: route)
        try await repository.save(
            BoardRepositorySnapshot(
                manifest: BoardManifest(id: id, name: name, contentRevision: 1), board: board, workspace: workspace))
        let items = await repository.packageURL(for: id).appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        for (fileName, data) in assets { try data.write(to: items.appendingPathComponent(fileName)) }
        return route
    }

    func packageURL(of route: BoardRoute) async throws -> URL {
        await (try library.repository(for: route)).packageURL(for: try #require(Self.id(of: route)))
    }

    /// Todos os arquivos de `directory` (caminho relativo → bytes), para provar que nada mudou.
    static func snapshot(of directory: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let base = directory.standardizedFileURL.path
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return result
        }
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            result[String(url.standardizedFileURL.path.dropFirst(base.count))] = try Data(contentsOf: url)
        }
        return result
    }
}

/// Gerador com semente fixa (SplitMix64): a mesma semente dá sempre a mesma sequência, e uma falha se repete.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Qual arquivo do pacote `.mural` o teste estraga.
enum CorruptedPackageFile: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case manifest = "manifest.json"
    case board = "board.json"
    case workspace = "view-state.json"

    var testDescription: String { rawValue }
}

@Suite("Pacotes .mural corrompidos na importação", .timeLimit(.minutes(5)))
struct CorruptedBoardImportTests {
    /// Um pacote bom exportado de uma biblioteca, os murais que já havia na biblioteca de destino e o que o teste precisa conferir.
    private struct Scenario {
        let source: LibraryFixture
        let destination: LibraryFixture
        let exported: URL
        let existingRoute: BoardRoute

        static func make() async throws -> Scenario {
            let source = try LibraryFixture()
            let destination = try LibraryFixture()
            let (board, assets) = EveryKindBoard.make()
            let route = try await source.add(
                name: "Origem", board: board, assets: assets,
                workspace: BoardWorkspaceState(contentRevision: 1, path: [.collection(board.items[board.items.count - 3].id)]))
            let exported = try await source.library.exportPackage(route)
            let existing = try await destination.add(
                name: "Existente", board: Board(items: [BoardItem(kind: .text, title: "Meu")]), assets: [:])
            return Scenario(source: source, destination: destination, exported: exported, existingRoute: existing)
        }

        func cleanUp() {
            source.cleanUp()
            destination.cleanUp()
        }

        /// Uma cópia do pacote bom, para o teste estragar à vontade.
        func copyOfPackage() throws -> URL {
            let copy = destination.root.appendingPathComponent("copia-\(UUID().uuidString).mural", isDirectory: true)
            try FileManager.default.copyItem(at: exported, to: copy)
            return copy
        }
    }

    /// O que a importação devolveu: o mural novo ou a recusa. A recusa é um `BoardLibraryError` ou, quando a biblioteca repassa de
    /// propósito o erro do repositório (manifesto ou mural ilegível), um `BoardRepositoryError`: os dois são recusa legítima.
    private enum Outcome {
        case imported(BoardRoute)
        case refused(BoardLibraryError)
        case refusedByRepository(BoardRepositoryError)

        /// A recusa, de qualquer um dos dois tipos, para as mensagens de teste.
        var refusal: (any Error)? {
            switch self {
            case .imported: nil
            case .refused(let error): error
            case .refusedByRepository(let error): error
            }
        }
    }

    /// Importa `package` e confere o que vale para QUALQUER pacote, bom ou estragado: erro sempre tipado; a origem intocada; a
    /// biblioteca de destino só ganha um mural quando a importação deu certo; e o mural que entra é um mural válido.
    @discardableResult
    private func importAndCheck(_ package: URL, in scenario: Scenario, _ label: String) async throws -> Outcome {
        let sourceBefore = try LibraryFixture.snapshot(of: package)
        let existingPackage = try await scenario.destination.packageURL(of: scenario.existingRoute)
        let existingBefore = try LibraryFixture.snapshot(of: existingPackage)
        let listedBefore = try await scenario.destination.library.listSaved().count
        let outcome: Outcome
        do {
            outcome = .imported(try await scenario.destination.library.importPackage(from: package))
        } catch let error as BoardLibraryError {
            outcome = .refused(error)
        } catch let error as BoardRepositoryError {
            outcome = .refusedByRepository(error)
        } catch {
            Issue.record("\(label): erro que não é BoardLibraryError nem BoardRepositoryError: \(error)")
            return .refused(.io("\(error)"))
        }
        #expect(try LibraryFixture.snapshot(of: package) == sourceBefore, "\(label): a origem mudou")
        #expect(try LibraryFixture.snapshot(of: existingPackage) == existingBefore, "\(label): outro mural da biblioteca mudou")
        let listedAfter = try await scenario.destination.library.listSaved().count
        let staging = try FileManager.default.contentsOfDirectory(
            at: await scenario.destination.library.importStagingDirectory, includingPropertiesForKeys: nil)
        #expect(staging.isEmpty, "\(label): sobrou pasta de preparo")
        switch outcome {
        case .refused, .refusedByRepository:
            #expect(listedAfter == listedBefore, "\(label): recusou, mas a biblioteca ganhou um mural")
        case .imported(let route):
            #expect(listedAfter == listedBefore + 1, "\(label): importou, mas a biblioteca não ganhou um mural")
            let snapshot = try #require(try await scenario.destination.library.open(route), "\(label)")
            Self.expectValid(snapshot.board, label)
        }
        return outcome
    }

    /// Um mural que entrou não pode trazer ids repetidos, pai que não existe, posição fora da faixa ou acima dos tetos.
    private static func expectValid(_ board: Board, _ label: String) {
        let ids = Set(board.items.map(\.id))
        #expect(ids.count == board.items.count, "\(label): ids repetidos")
        #expect(board.items.allSatisfy { $0.parentID == nil || ids.contains($0.parentID!) }, "\(label): pai inexistente")
        let limit = BoardLayout.maximumCoordinate
        #expect(
            board.items.allSatisfy {
                $0.position.x.isFinite && $0.position.y.isFinite && abs($0.position.x) <= limit && abs($0.position.y) <= limit
            },
            "\(label): posição fora da faixa")
        #expect(board.items.count <= BoardPackageLimits.defaultMaximumItems, "\(label)")
        #expect(board.ink.count <= Board.maximumInkStrokes && board.connectors.count <= Board.maximumConnectors, "\(label)")
        #expect(board.formatVersion >= board.requiredFormatVersion, "\(label): versão do formato menor que a exigida")
    }

    private func overwrite(_ file: CorruptedPackageFile, in package: URL, with data: Data) throws {
        try data.write(to: package.appendingPathComponent(file.rawValue))
    }

    private func original(_ file: CorruptedPackageFile, in package: URL) throws -> Data {
        try Data(contentsOf: package.appendingPathComponent(file.rawValue))
    }

    // MARK: Arquivos que não são JSON

    @Test("o pacote bom importa, e é o ponto de partida dos testes abaixo")
    func goodPackageImports() async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        guard case .imported = try await importAndCheck(scenario.exported, in: scenario, "pacote bom") else {
            Issue.record("o pacote bom foi recusado")
            return
        }
    }

    @Test(
        "arquivo vazio, JSON de outra forma, lixo binário e aninhamento absurdo são recusados sem estragar nada",
        arguments: CorruptedPackageFile.allCases)
    func nonJSONShapesAreRefusedOrTolerated(_ file: CorruptedPackageFile) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        var generator = SeededGenerator(state: 7)
        let garbage = Data((0..<4_096).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let valid = try original(file, in: scenario.exported)
        let utf16 = String(decoding: valid, as: UTF8.self).data(using: .utf16LittleEndian)!
        let bom = Data([0xEF, 0xBB, 0xBF]) + valid
        let cases: [(String, Data)] = [
            ("vazio", Data()), ("null", Data("null".utf8)), ("lista vazia", Data("[]".utf8)), ("objeto vazio", Data("{}".utf8)),
            ("texto", Data("\"texto\"".utf8)), ("número", Data("123".utf8)), ("chave aberta", Data("{".utf8)),
            ("só espaços", Data("   \n\t ".utf8)), ("lixo binário", garbage), ("UTF-16", utf16), ("BOM de UTF-8", bom),
            ("lixo depois do JSON", valid + Data("}}}".utf8)),
            ("nulos no meio", valid.prefix(valid.count / 2) + Data(count: 8) + valid.suffix(valid.count / 2)),
            ("100 mil listas aninhadas", Data(String(repeating: "[", count: 100_000).utf8)),
            ("100 mil objetos aninhados", Data(String(repeating: #"{"a":"#, count: 100_000).utf8)),
            ("1 MiB de zeros", Data(count: 1_048_576)),
        ]
        for (name, data) in cases {
            let package = try scenario.copyOfPackage()
            try overwrite(file, in: package, with: data)
            let outcome = try await importAndCheck(package, in: scenario, "\(file.rawValue) \(name)")
            // O estado de visualização é opcional: nunca impede a importação do mural.
            if file == .workspace, let error = outcome.refusal {
                Issue.record("\(file.rawValue) \(name): o estado de visualização ilegível recusou o mural inteiro (\(error))")
            }
            // O manifesto e o mural são obrigatórios: sem JSON legível a importação recusa.
            if file != .workspace, case .imported = outcome, !["BOM de UTF-8", "UTF-16", "lixo depois do JSON"].contains(name) {
                Issue.record("\(file.rawValue) \(name): foi importado, e o arquivo não é um JSON legível")
            }
        }
    }

    @Test(
        "cortar o arquivo em qualquer ponto nunca cai, nunca estraga a biblioteca e o mural que entra é válido",
        arguments: CorruptedPackageFile.allCases)
    func truncationSweep(_ file: CorruptedPackageFile) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let valid = try original(file, in: scenario.exported)
        // 30 pontos espalhados pelo arquivo, mais os últimos bytes (onde falta só o fecho do JSON).
        var lengths = Set((0..<30).map { valid.count * $0 / 30 })
        lengths.formUnion([valid.count - 1, valid.count - 2, valid.count - 3, 1])
        for length in lengths.sorted() {
            let package = try scenario.copyOfPackage()
            try overwrite(file, in: package, with: valid.prefix(length))
            let outcome = try await importAndCheck(package, in: scenario, "\(file.rawValue) cortado em \(length) de \(valid.count)")
            if file == .workspace, let error = outcome.refusal {
                Issue.record("\(file.rawValue) cortado em \(length): o estado de visualização cortado recusou o mural inteiro (\(error))")
            }
            if file != .workspace, case .imported = outcome {
                Issue.record("\(file.rawValue) cortado em \(length) de \(valid.count): foi importado, e o JSON está incompleto")
            }
        }
    }

    @Test(
        "trocar um byte qualquer do arquivo nunca cai, nunca estraga a biblioteca e o mural que entra é válido",
        arguments: CorruptedPackageFile.allCases)
    func byteFlipSweep(_ file: CorruptedPackageFile) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let valid = try original(file, in: scenario.exported)
        var generator = SeededGenerator(state: UInt64(file.rawValue.utf8.count))
        for round in 0..<40 {
            var damaged = valid
            let position = Int.random(in: 0..<damaged.count, using: &generator)
            damaged[position] ^= UInt8.random(in: 1...255, using: &generator)
            let package = try scenario.copyOfPackage()
            try overwrite(file, in: package, with: damaged)
            let outcome = try await importAndCheck(package, in: scenario, "\(file.rawValue) byte \(position) trocado (rodada \(round))")
            if file == .workspace, let error = outcome.refusal {
                Issue.record("\(file.rawValue) byte \(position) trocado: o estado de visualização recusou o mural inteiro (\(error))")
            }
        }
    }

    // MARK: Mural legível, mas com conteúdo que não faz sentido

    private func editBoard(_ package: URL, _ change: (inout [String: Any]) -> Void) throws {
        var object = try #require(try JSONSerialization.jsonObject(with: original(.board, in: package)) as? [String: Any])
        change(&object)
        try overwrite(.board, in: package, with: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }

    private func editItem(_ package: URL, at index: Int = 0, _ change: @escaping (inout [String: Any]) -> Void) throws {
        try editBoard(package) { board in
            var items = board["items"] as? [[String: Any]] ?? []
            change(&items[index])
            board["items"] = items
        }
    }

    @Test("id repetido, pai que não existe e pasta que contém a si mesma são recusados com o erro certo")
    func structuralDefectsAreNamed() async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }

        let duplicate = try scenario.copyOfPackage()
        try editBoard(duplicate) { board in
            var items = board["items"] as? [[String: Any]] ?? []
            items.append(items[0])
            board["items"] = items
        }
        let duplicateOutcome = try await importAndCheck(duplicate, in: scenario, "id repetido")
        guard case .refused(.portable(.duplicateItemID)) = duplicateOutcome else {
            Issue.record("id repetido: esperava duplicateItemID, veio \(duplicateOutcome)")
            return
        }

        let orphan = try scenario.copyOfPackage()
        try editItem(orphan) { $0["parentID"] = UUID().uuidString }
        let orphanOutcome = try await importAndCheck(orphan, in: scenario, "pai inexistente")
        guard case .refused(.portable(.invalidItemParent)) = orphanOutcome else {
            Issue.record("pai inexistente: esperava invalidItemParent, veio \(orphanOutcome)")
            return
        }

        let loop = try scenario.copyOfPackage()
        try editBoard(loop) { board in
            var items = board["items"] as? [[String: Any]] ?? []
            let folderIndex = items.firstIndex { ($0["kind"] as? String) == "folder" } ?? 0
            items[folderIndex]["parentID"] = items[folderIndex]["id"]
            board["items"] = items
        }
        let loopOutcome = try await importAndCheck(loop, in: scenario, "pasta dentro de si mesma")
        guard case .refused(.portable(.invalidItemParent)) = loopOutcome else {
            Issue.record("pasta dentro de si mesma: esperava invalidItemParent, veio \(loopOutcome)")
            return
        }
    }

    @Test(
        "coordenada enorme, infinita ou que não é número nunca derruba a importação",
        arguments: ["1e999", "-1e999", "1e308", "-1e308", "9007199254740993", "0.1e-400", "\"NaN\"", "null", "\"Infinity\""])
    func absurdCoordinates(_ literal: String) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        // Troca no texto do JSON, porque o `JSONSerialization` nem sequer escreve esses números.
        let package = try scenario.copyOfPackage()
        let text = String(decoding: try original(.board, in: package), as: UTF8.self)
        let range = try #require(text.range(of: #""position":{"x":"#))
        let end = try #require(text[range.upperBound...].firstIndex(of: ","))
        try overwrite(.board, in: package, with: Data(text.replacingCharacters(in: range.upperBound..<end, with: literal).utf8))
        let outcome = try await importAndCheck(package, in: scenario, "coordenada \(literal)")
        if case .imported(let route) = outcome {
            let board = try #require(try await scenario.destination.library.open(route)).board
            #expect(board.items.allSatisfy { $0.position.x.isFinite && abs($0.position.x) <= BoardLayout.maximumCoordinate }, "\(literal)")
        }
    }

    /// Um campo do cartão trocado por um valor de outro tipo (o valor em JSON, para o argumento do teste ser `Sendable`).
    struct FieldDamage: Sendable, CustomTestStringConvertible {
        let field: String
        let json: String
        var testDescription: String { "\(field) = \(json)" }
    }

    static let fieldDamages: [FieldDamage] = [
        ("id", #""nao-e-uuid""#), ("id", "5"), ("kind", #""quantum""#), ("kind", "7"), ("title", "42"), ("createdAt", #""ontem""#),
        ("createdAt", "true"), ("position", #""centro""#), ("position", "[1,2]"), ("fileName", #"["a"]"#), ("tags", #""uma""#),
        ("checklist", #""x""#),
    ].map { FieldDamage(field: $0.0, json: $0.1) }

    @Test("campo do cartão com o tipo errado recusa o pacote em vez de importar um cartão pela metade", arguments: fieldDamages)
    func wrongFieldTypes(_ damage: FieldDamage) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let package = try scenario.copyOfPackage()
        let value = try JSONSerialization.jsonObject(with: Data(damage.json.utf8), options: [.fragmentsAllowed])
        try editItem(package) { $0[damage.field] = value }
        let outcome = try await importAndCheck(package, in: scenario, damage.testDescription)
        if case .imported = outcome { Issue.record("\(damage.testDescription): o pacote com o campo inválido foi importado") }
    }

    @Test(
        "lista de cartões nula, de outro tipo ou com elemento inválido é recusada",
        arguments: ["null", "\"x\"", "[null]", "[1]", "[{}]", "{}"])
    func wrongItemsList(_ literal: String) async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let package = try scenario.copyOfPackage()
        try overwrite(.board, in: package, with: Data(#"{"formatVersion":1,"items":\#(literal)}"#.utf8))
        let outcome = try await importAndCheck(package, in: scenario, "items = \(literal)")
        if case .imported = outcome { Issue.record("items = \(literal): foi importado") }
    }

    @Test("manifesto com nome impossível, versão absurda ou id que não é UUID nunca derruba a importação")
    func hostileManifests() async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let names = ["../fora", "a/b", "a:b", "\u{0}", "", String(repeating: "x", count: 5_000), "\n\n", "💥\u{200D}", "CON", "."]
        for name in names {
            let package = try scenario.copyOfPackage()
            var manifest = try #require(JSONSerialization.jsonObject(with: original(.manifest, in: package)) as? [String: Any])
            manifest["name"] = name
            try overwrite(.manifest, in: package, with: JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]))
            let outcome = try await importAndCheck(package, in: scenario, "nome \(name.prefix(20).debugDescription)")
            if case .imported(let route) = outcome {
                // O nome vira nome de arquivo (cópia no iCloud Drive): o que entra tem de ser aceito pelo macOS.
                let imported = try #require(try await scenario.destination.library.open(route))
                #expect(
                    BoardName.issue(in: imported.manifest.name) == nil,
                    "nome \(name.prefix(20).debugDescription) entrou como \(imported.manifest.name.prefix(20).debugDescription)")
            }
        }
        for (key, value) in [("schemaVersion", -1), ("schemaVersion", 0), ("contentRevision", -5), ("workspaceRevision", Int.min)]
            as [(String, Int)]
        {
            let package = try scenario.copyOfPackage()
            var manifest = try #require(JSONSerialization.jsonObject(with: original(.manifest, in: package)) as? [String: Any])
            manifest[key] = value
            try overwrite(.manifest, in: package, with: JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]))
            try await importAndCheck(package, in: scenario, "\(key) = \(value)")
        }
    }

    @Test("cartão de imagem com arquivo de 0 byte, truncado ou que não é imagem importa sem cair e sem metadados falsos")
    func brokenImageAssets() async throws {
        let scenario = try await Scenario.make()
        defer { scenario.cleanUp() }
        let png = EveryKindBoard.pngData()
        let variants: [(String, Data)] = [
            ("0 byte", Data()), ("metade do PNG", png.prefix(png.count / 2)), ("só a assinatura", png.prefix(8)),
            ("texto", Data("isto não é uma imagem".utf8)), ("zeros", Data(count: 4_096)),
        ]
        for (name, data) in variants {
            let package = try scenario.copyOfPackage()
            let imageName = try #require(EveryKindBoard.sample(for: .image, number: 0).fileName)
            try data.write(to: package.appendingPathComponent("Items").appendingPathComponent(imageName))
            let outcome = try await importAndCheck(package, in: scenario, "imagem \(name)")
            if case .imported(let route) = outcome {
                let board = try #require(try await scenario.destination.library.open(route)).board
                let image = try #require(board.items.first { $0.kind == .image })
                if let metadata = image.imageMetadata {
                    #expect(metadata.pixelWidth >= 0 && metadata.pixelHeight >= 0 && metadata.fileSizeBytes == data.count, "imagem \(name)")
                }
            }
        }
    }
}

@Suite("Mural salvo na biblioteca com arquivo corrompido", .timeLimit(.minutes(5)))
struct CorruptedLibraryBoardTests {
    @Test(
        "cortado em qualquer ponto, um arquivo do mural nunca derruba a listagem nem a abertura, e o board.json não é regravado",
        arguments: CorruptedPackageFile.allCases)
    func truncatedFilesInTheLibrary(_ file: CorruptedPackageFile) async throws {
        let fixture = try LibraryFixture()
        defer { fixture.cleanUp() }
        let (board, assets) = EveryKindBoard.make()
        let healthy = try await fixture.add(name: "Saudável", board: Board(items: [BoardItem(kind: .text, title: "Meu")]), assets: [:])
        let broken = try await fixture.add(name: "Estragado", board: board, assets: assets)
        let package = try await fixture.packageURL(of: broken)
        let target = package.appendingPathComponent(file.rawValue)
        let valid = try Data(contentsOf: target)
        var lengths = Set((0..<12).map { valid.count * $0 / 12 })
        lengths.formUnion([valid.count - 1, 1])
        for length in lengths.sorted() {
            try valid.prefix(length).write(to: target)
            let before = [
                "board.json": try Data(contentsOf: package.appendingPathComponent("board.json")),
                "manifest.json": try Data(contentsOf: package.appendingPathComponent("manifest.json")),
            ]
            let beforeHealthy = try LibraryFixture.snapshot(of: try await fixture.packageURL(of: healthy))
            // A listagem sempre devolve o mural saudável, e o estragado entra na lista de ilegíveis (ou continua legível).
            let listing = try await fixture.library.listSavedReport()
            #expect(
                listing.entries.contains { $0.route == healthy }, "\(file.rawValue) cortado em \(length): o mural saudável sumiu da lista")
            do {
                _ = try await fixture.library.open(broken)
            } catch is BoardLibraryError {
            } catch is BoardRepositoryError {
            } catch {
                Issue.record("\(file.rawValue) cortado em \(length): erro de tipo inesperado ao abrir: \(error)")
            }
            do {
                _ = try await fixture.library.readBoard(broken)
            } catch is BoardLibraryError {
            } catch is BoardRepositoryError {
            } catch {
                Issue.record("\(file.rawValue) cortado em \(length): erro de tipo inesperado ao ler: \(error)")
            }
            // O que é lido nunca é regravado por cima (o view-state ilegível vai para a quarentena, e isso é de propósito).
            for name in ["board.json", "manifest.json"] {
                let after = try Data(contentsOf: package.appendingPathComponent(name))
                #expect(after == before[name], "\(file.rawValue) cortado em \(length): \(name) foi regravado")
            }
            #expect(try LibraryFixture.snapshot(of: try await fixture.packageURL(of: healthy)) == beforeHealthy, "o mural saudável mudou")
        }
    }
}

@Suite("Imagens e livros de 0 byte ou truncados na importação de arquivos", .timeLimit(.minutes(2)))
struct BrokenMediaImportTests {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MuralF03-media-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func items(_ folder: URL) -> URL { folder.appendingPathComponent("Items", isDirectory: true) }

    private func leftovers(_ folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: items(folder).path)) ?? []
    }

    @Test("o inspetor de imagem devolve nil para arquivo de 0 byte, lixo, pasta e arquivo que não existe")
    func inspectorRefusesWhatIsNotAnImage() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let empty = folder.appendingPathComponent("vazia.png")
        let garbage = folder.appendingPathComponent("lixo.png")
        FileManager.default.createFile(atPath: empty.path, contents: Data())
        try Data(count: 2_048).write(to: garbage)
        #expect(ImageInspector.inspect(empty) == nil)
        #expect(ImageInspector.inspect(garbage) == nil)
        #expect(ImageInspector.inspect(folder) == nil)
        #expect(ImageInspector.inspect(folder.appendingPathComponent("nao-existe.png")) == nil)
    }

    @Test(
        "importar arquivo de mídia de 0 byte ou truncado nunca cai e nunca inventa metadados",
        arguments: ["png", "jpg", "heic", "gif", "tiff", "pdf", "mov", "m4a"])
    func zeroByteMedia(_ fileExtension: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let importer = ItemImporter(itemsDirectory: items(folder))
        let png = EveryKindBoard.pngData()
        for (name, data) in [("0 byte", Data()), ("truncado", png.prefix(png.count / 2)), ("lixo", Data(count: 1_024))] {
            let source = folder.appendingPathComponent("arquivo-\(name.replacingOccurrences(of: " ", with: "")).\(fileExtension)")
            try data.write(to: source)
            do {
                let item = try importer.importFile(at: source)
                if item.kind == .image, let metadata = item.imageMetadata {
                    #expect(metadata.pixelWidth > 0 || metadata.fileSizeBytes == data.count, "\(fileExtension) \(name)")
                }
                // O que entrou tem o arquivo na pasta de itens, e o original continua onde estava.
                if let url = importer.fileURL(for: item), item.kind.storesFile {
                    #expect(FileManager.default.fileExists(atPath: url.path), "\(fileExtension) \(name)")
                }
            } catch is ImportError {
            }
            #expect(FileManager.default.fileExists(atPath: source.path), "a origem foi apagada")
        }
    }

    @Test("imagem colada numa nota com 0 byte, truncada ou que não é imagem é recusada e não deixa arquivo em Items/")
    func brokenNoteImages() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let importer = ItemImporter(itemsDirectory: items(folder))
        let png = EveryKindBoard.pngData()
        for data in [Data(), Data(count: 512), Data("texto".utf8), png.prefix(8)] {
            #expect(throws: ImportError.self) { _ = try importer.importNoteImage(data: data, fileExtension: "png") }
        }
        #expect(leftovers(folder).isEmpty, "sobrou arquivo de imagem recusada: \(leftovers(folder))")
        // A mesma entrada, mas a imagem boa continua entrando.
        let attachment = try importer.importNoteImage(data: png, fileExtension: "png")
        #expect(attachment.pixelWidth == 2 && attachment.pixelHeight == 2)
    }

    @Test(
        "livro EPUB de 0 byte, truncado ou que não é zip é recusado como livro ilegível e não deixa arquivo parcial",
        arguments: ["0 byte", "texto", "zeros", "PK solto"])
    func brokenBooks(_ name: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let importer = ItemImporter(itemsDirectory: items(folder))
        let data: Data =
            switch name {
            case "0 byte": Data()
            case "texto": Data("isto não é um livro".utf8)
            case "zeros": Data(count: 4_096)
            default: Data([0x50, 0x4B, 0x03, 0x04])
            }
        let source = folder.appendingPathComponent("livro.epub")
        try data.write(to: source)
        #expect(throws: ImportError.self) { _ = try importer.importBook(at: source) }
        #expect(leftovers(folder).isEmpty, "sobrou arquivo parcial de livro recusado: \(leftovers(folder))")
        #expect(FileManager.default.fileExists(atPath: source.path), "a origem foi apagada")
    }
}
