import Foundation
import Testing

@testable import MuralKit

/// Um mural de amostra com nome, para o argumento do teste dizer qual caso falhou.
struct RoundTripSample: Sendable, CustomTestStringConvertible {
    let name: String
    let board: Board
    var testDescription: String { name }

    /// Murais que cobrem todos os tipos de cartão e os recursos que mexem no formato, um por um e todos juntos.
    static let all: [RoundTripSample] = {
        var samples: [RoundTripSample] = [
            .init(name: "vazio", board: Board()),
            .init(name: "todos os tipos", board: EveryKindBoard.make().board),
            .init(name: "exemplo da galeria", board: SampleBoard.make(now: EveryKindBoard.reference)),
            // Remonta o mural pelo inicializador, que calcula a versão do formato a partir do conteúdo.
            .init(name: "um de cada tipo sem arquivo", board: normalized(SampleBoard.cardTour(now: EveryKindBoard.reference))),
            .init(name: "texto hostil", board: hostileTextBoard()),
            .init(name: "números difíceis", board: hardNumbersBoard()),
        ]
        // Um mural por tipo de cartão: se um tipo mexe no formato sozinho, o caso que falha tem o nome dele.
        for (number, kind) in ItemKind.allCases.enumerated() {
            samples.append(.init(name: "só \(kind.rawValue)", board: Board(items: [EveryKindBoard.sample(for: kind, number: number)])))
        }
        return samples
    }()

    private static func normalized(_ board: Board) -> Board {
        Board(items: board.items, freeTexts: board.freeTexts, ink: board.ink, connectors: board.connectors, diagrams: board.diagrams)
    }

    /// Texto que um usuário real cola: nulo, separadores de linha do Unicode, emoji composto, direita para a esquerda, acento solto,
    /// "é" decomposto e composto, o caractere de ordem de bytes e aspas e barras que o JSON precisa escapar.
    private static func hostileTextBoard() -> Board {
        let texts = [
            "nulo \u{0} no meio", "separadores \u{2028} e \u{2029} e \u{85}", "família 👨‍👩‍👧‍👦 e bandeira 🇧🇷", "שלום עולם مرحبا",
            "\u{301}acento solto", "e\u{301} decomposto e é composto", "\u{FEFF}com marca de ordem de bytes",
            "aspas \" barra \\ e / e \t tab",
            "linha\r\ncom CRLF\re CR", String(repeating: "a", count: 100_000),
        ]
        let items = texts.enumerated().map { number, text in
            BoardItem(
                id: UUID(uuidString: String(format: "10000000-0000-4000-8000-%012d", number))!, kind: .text, title: String(text.prefix(40)),
                createdAt: EveryKindBoard.reference, text: text, caption: text, tags: [String(text.prefix(20))])
        }
        return Board(
            items: items,
            freeTexts: [
                BoardFreeText(
                    id: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!, text: "👍🏽 livre", createdAt: EveryKindBoard.reference)
            ])
    }

    /// Números cuja forma em texto costuma perder um bit: frações binárias, subnormais, o maior finito e datas com nanossegundos.
    private static func hardNumbersBoard() -> Board {
        let values: [Double] = [
            0.1, 0.2 + 0.1, 1e-7, 123_456_789.123_456_789, 5e-324, 2.2250738585072014e-308, -0.0, 1e15 + 0.3, 9_007_199_254_740_994,
        ]
        let items = values.enumerated().map { number, value in
            BoardItem(
                id: UUID(uuidString: String(format: "30000000-0000-4000-8000-%012d", number))!, kind: .sticky, title: "n\(number)",
                createdAt: Date(timeIntervalSinceReferenceDate: 700_000_000.123_456_789 + Double(number) * 1e-7),
                position: BoardPoint(x: value, y: -value), text: "x", size: BoardSize(width: abs(value), height: 1))
        }
        return Board(items: items)
    }
}

/// As mesmas regras de gravação do `BoardRepository`: chaves em ordem e a data como número de segundos (guarda os nanossegundos).
private func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .custom { date, encoder in
        var container = encoder.singleValueContainer()
        try container.encode(date.timeIntervalSinceReferenceDate)
    }
    encoder.outputFormatting = .sortedKeys
    return encoder
}

private func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        Date(timeIntervalSinceReferenceDate: try decoder.singleValueContainer().decode(Double.self))
    }
    return decoder
}

/// A versão do formato que a build 30 (TestFlight 2.1.5, tag `v2.1.5`) entende: `Board.currentFormatVersion` daquela tag. Acima
/// disso a build 30 recusa o mural em vez de lê-lo (e perder o que não conhece ao regravar).
private let build30FormatVersion = 19

@Suite("Ida e volta do formato do mural", .timeLimit(.minutes(5)))
struct BoardRoundTripTests {
    @Test("o mural de todos os tipos tem mesmo todos os tipos de cartão e os recursos do formato")
    func everyKindIsCovered() {
        let board = EveryKindBoard.make().board
        #expect(Set(board.items.map(\.kind)) == Set(ItemKind.allCases), "um tipo de cartão novo precisa de exemplo em `EveryKindBoard`")
        #expect(board.items.contains { $0.parentID != nil && $0.kind == .folder }, "pasta dentro de pasta")
        #expect(board.items.contains { $0.folderPosition != nil } && board.items.contains { !$0.tags.isEmpty })
        #expect(board.items.contains { $0.colorTag != nil } && board.items.contains { !$0.highlights.isEmpty })
        #expect(board.items.contains { $0.attachments?.isEmpty == false } && board.items.contains { $0.size != nil })
        #expect(!board.freeTexts.isEmpty && !board.ink.isEmpty && !board.connectors.isEmpty)
        #expect(board.formatVersion == board.requiredFormatVersion)
    }

    @Test("o mural de exemplo `cardTour` grava a versão de formato que os cartões dele pedem")
    func cardTourRecordsTheFormatItsCardsNeed() {
        let tour = SampleBoard.cardTour(now: EveryKindBoard.reference)
        #expect(tour.formatVersion == tour.requiredFormatVersion)
    }

    // MARK: Só o modelo

    @Test("gravar, ler e gravar de novo dá os mesmos bytes e o mesmo mural", arguments: RoundTripSample.all)
    func modelRoundTrip(_ sample: RoundTripSample) throws {
        let first = try encoder().encode(sample.board)
        let decoded = try decoder().decode(Board.self, from: first)
        #expect(decoded == sample.board, "\(sample.name): o mural lido não é o gravado")
        let second = try encoder().encode(decoded)
        let sameBytes = first == second
        #expect(sameBytes, "\(sample.name): os bytes mudaram na segunda gravação")
        #expect(decoded.formatVersion == sample.board.formatVersion, "\(sample.name)")
        #expect(sample.board.formatVersion >= sample.board.requiredFormatVersion, "\(sample.name): a versão gravada é menor que a exigida")
    }

    @Test(
        "números e datas voltam bit a bit, sem perder nem um nanossegundo",
        arguments: RoundTripSample.all.filter { $0.name == "números difíceis" })
    func numbersComeBackBitForBit(_ sample: RoundTripSample) throws {
        let decoded = try decoder().decode(Board.self, from: encoder().encode(sample.board))
        for (original, back) in zip(sample.board.items, decoded.items) {
            #expect(original.position.x.bitPattern == back.position.x.bitPattern, "x de \(original.title)")
            #expect(original.position.y.bitPattern == back.position.y.bitPattern, "y de \(original.title)")
            #expect(original.size?.width.bitPattern == back.size?.width.bitPattern, "largura de \(original.title)")
            #expect(
                original.createdAt.timeIntervalSinceReferenceDate.bitPattern == back.createdAt.timeIntervalSinceReferenceDate.bitPattern,
                "data de \(original.title)")
        }
    }

    @Test(
        "o texto volta com os mesmos bytes: nenhuma forma de Unicode é trocada na ida e volta",
        arguments: RoundTripSample.all.filter { $0.name == "texto hostil" })
    func textKeepsItsExactBytes(_ sample: RoundTripSample) throws {
        let decoded = try decoder().decode(Board.self, from: encoder().encode(sample.board))
        for (original, back) in zip(sample.board.items, decoded.items) {
            // `==` de `String` ignora a forma do Unicode ("é" composto vale "é" decomposto): a conferência é por UTF-8.
            #expect(Array((original.text ?? "").utf8) == Array((back.text ?? "").utf8), "texto de \(original.title)")
            #expect(Array(original.title.utf8) == Array(back.title.utf8), "título de \(original.title)")
            #expect(original.tags.map { Array($0.utf8) } == back.tags.map { Array($0.utf8) }, "etiquetas de \(original.title)")
        }
        #expect(sample.board.freeTexts.map { Array($0.text.utf8) } == decoded.freeTexts.map { Array($0.text.utf8) })
    }

    // MARK: Pelos arquivos da biblioteca

    @Test("salvar o mural lido do disco, sem mudar nada, não muda os arquivos do pacote")
    func savingWhatWasReadKeepsTheFiles() async throws {
        let fixture = try LibraryFixture()
        defer { fixture.cleanUp() }
        let (board, assets) = EveryKindBoard.make()
        let workspace = BoardWorkspaceState(
            contentRevision: 1, path: [.collection(board.items[board.items.count - 3].id)],
            openStretches: [board.items[3].id: OpenStretchMemory(source: "Uma. Duas.", openIDs: [])], themePalette: "warm",
            foldOverrides: [board.items[3].id: false])
        let route = try await fixture.add(name: "Ida e volta", board: board, assets: assets, workspace: workspace)
        let package = try await fixture.packageURL(of: route)
        let first = try LibraryFixture.snapshot(of: package)

        let snapshot = try #require(try await fixture.library.open(route))
        #expect(snapshot.board == board && snapshot.workspace.foldOverrides == workspace.foldOverrides)
        try await fixture.library.repository(for: route).save(snapshot)
        let second = try LibraryFixture.snapshot(of: package)

        #expect(Set(first.keys) == Set(second.keys), "mudou o conjunto de arquivos do pacote")
        for name in ["/board.json", "/view-state.json"] {
            let same = first[name] == second[name]
            #expect(first[name]?.isEmpty == false && same, "\(name) mudou ao ser regravado sem alteração")
        }
        #expect(first.keys.contains { $0.hasPrefix("/Items/") }, "o pacote não tem arquivos em Items/")
        for (name, data) in first where name.hasPrefix("/Items/") {
            let same = second[name] == data
            #expect(same, "\(name) mudou")
        }
        // O manifesto guarda a data e a revisão da gravação: o que identifica o mural não muda.
        let manifestBefore = try decoder().decode(BoardManifest.self, from: try #require(first["/manifest.json"]))
        let manifestAfter = try decoder().decode(BoardManifest.self, from: try #require(second["/manifest.json"]))
        #expect(manifestBefore.id == manifestAfter.id && manifestBefore.name == manifestAfter.name)
        #expect(manifestBefore.createdAt == manifestAfter.createdAt && manifestBefore.schemaVersion == manifestAfter.schemaVersion)
        #expect(manifestBefore.cloud == manifestAfter.cloud)
        // O que a biblioteca de fato gravou (e não só o codificador-réplica deste arquivo) é legível pelo tipo da build 30.
        try expectBuild30Reads(try #require(second["/board.json"]), matches: board, "board.json gravado pela biblioteca")
    }

    @Test("exportar, importar e exportar de novo: a importação só tira o que é local, e daí em diante o board.json não muda mais")
    func exportImportExportKeepsTheBoard() async throws {
        let source = try LibraryFixture()
        let destination = try LibraryFixture()
        defer {
            source.cleanUp()
            destination.cleanUp()
        }
        let (board, assets) = EveryKindBoard.make()
        let route = try await source.add(name: "Origem", board: board, assets: assets)
        let firstExport = try await source.library.exportPackage(route)

        // A importação desliga o lembrete do app Lembretes e tira da referência a arquivo o que é só deste Mac (atalho de acesso,
        // caminho e "sumiu"), relê os metadados da imagem do arquivo e tira da música o que é do catálogo. O resto volta igual.
        let imported = try await destination.library.importPackage(from: firstExport)
        let first = try #require(try await destination.library.open(imported)).board
        #expect(first.items.map(\.id) == board.items.map(\.id), "a ordem ou os ids dos cartões mudaram")
        for (original, back) in zip(board.items, first.items) {
            let changed = original.changedFields(from: back)
            #expect(
                changed.isSubset(of: [.imageMetadata, .reminder, .fileReference, .music]),
                "\(original.kind): mudou \(changed.map(\.rawValue).sorted())")
            #expect(back.music == original.music.map(SharedFieldPolicy.sharedMusic), "da música saiu mais que o catálogo e o id local")
        }
        #expect(first.freeTexts == board.freeTexts && first.ink == board.ink && first.connectors == board.connectors)
        #expect(first.formatVersion == board.formatVersion)

        // Da segunda volta em diante, nada muda: nem o mural, nem os bytes do board.json, nem os arquivos de Items/.
        let secondExport = try await destination.library.exportPackage(imported)
        let again = try await destination.library.importPackage(from: secondExport)
        let second = try #require(try await destination.library.open(again)).board
        #expect(second == first, "a segunda volta ainda mudou o mural")
        let thirdExport = try await destination.library.exportPackage(again)
        let secondBytes = try Data(contentsOf: secondExport.appendingPathComponent("board.json"))
        let thirdBytes = try Data(contentsOf: thirdExport.appendingPathComponent("board.json"))
        let same = secondBytes == thirdBytes
        #expect(same, "o board.json mudou na segunda volta")
        let secondAssets = try LibraryFixture.snapshot(of: secondExport.appendingPathComponent("Items"))
        let thirdAssets = try LibraryFixture.snapshot(of: thirdExport.appendingPathComponent("Items"))
        #expect(secondAssets == thirdAssets, "os arquivos de Items/ mudaram")
        #expect(Set(secondAssets.keys) == Set(assets.keys.map { "/\($0)" }), "os arquivos exportados não são os que os cartões citam")
    }

    // MARK: A build anterior lê o que esta grava

    /// O `BoardItem` da build 30 (tag `v2.1.5`), só a leitura: as mesmas chaves e as mesmas regras. Os tipos de dentro (lista,
    /// música, link…) não mudaram desde a tag, então são os de hoje. Do que a build 30 não conhece (`titleSetByUser`) ela
    /// ignora a chave, como o `Codable` sintetizado faz.
    private struct Build30Item: Decodable {
        let id: UUID
        let kind: ItemKind
        let title: String
        let createdAt: Date
        let parentID: UUID?
        let position: BoardPoint
        let fileName: String?
        let text: String?
        let caption: String?
        let checklist: ChecklistDocument?
        let stickyColor: StickyColor?
        let imageMetadata: ImageMetadata?
        let tag: String?
        let keySentences: KeySentenceRecord?
        let link: LinkInfo?
        let reminder: ReminderSnapshot?
        let music: MusicSnapshot?
        let contact: ContactSnapshot?
        let fileReference: FileReferenceInfo?
        let appLink: AppLinkSnapshot?
        let colorTag: TagColor?
        let tags: [String]
        let highlights: [PDFHighlight]
        let attachments: [NoteAttachment]?
        let folderPosition: BoardPoint?
        let size: BoardSize?

        private enum CodingKeys: String, CodingKey {
            case id, kind, title, createdAt, parentID, position, fileName, text, caption
            case checklist, stickyColor, imageMetadata, tag, keySentences, link, reminder, music, contact, fileReference, appLink
            case colorTag, tags, highlights, attachments, folderPosition, size
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(ItemKind.self, forKey: .kind)
            let legacyText = try container.decodeIfPresent(String.self, forKey: .text)
            id = try container.decode(UUID.self, forKey: .id)
            title = try container.decode(String.self, forKey: .title)
            createdAt = try container.decode(Date.self, forKey: .createdAt)
            parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
            position = try container.decodeIfPresent(BoardPoint.self, forKey: .position) ?? .zero
            fileName = try container.decodeIfPresent(String.self, forKey: .fileName)
            text = kind == .image ? nil : legacyText
            caption = try container.decodeIfPresent(String.self, forKey: .caption) ?? (kind == .image ? legacyText : nil)
            checklist = try container.decodeIfPresent(ChecklistDocument.self, forKey: .checklist)
            stickyColor = try container.decodeIfPresent(StickyColor.self, forKey: .stickyColor)
            imageMetadata = try container.decodeIfPresent(ImageMetadata.self, forKey: .imageMetadata)
            tag = try container.decodeIfPresent(String.self, forKey: .tag)
            keySentences = try container.decodeIfPresent(KeySentenceRecord.self, forKey: .keySentences)
            link = try container.decodeIfPresent(LinkInfo.self, forKey: .link)
            reminder = try container.decodeIfPresent(ReminderSnapshot.self, forKey: .reminder)
            music = try container.decodeIfPresent(MusicSnapshot.self, forKey: .music)
            contact = try container.decodeIfPresent(ContactSnapshot.self, forKey: .contact)
            fileReference = try container.decodeIfPresent(FileReferenceInfo.self, forKey: .fileReference)
            appLink = try container.decodeIfPresent(AppLinkSnapshot.self, forKey: .appLink)
            colorTag = try container.decodeIfPresent(TagColor.self, forKey: .colorTag)
            tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
            highlights = try container.decodeIfPresent(PDFHighlightList.self, forKey: .highlights)?.highlights ?? []
            attachments = try container.decodeIfPresent([NoteAttachment].self, forKey: .attachments)
            folderPosition = try container.decodeIfPresent(BoardPoint.self, forKey: .folderPosition)
            size = try container.decodeIfPresent(BoardSize.self, forKey: .size)
        }
    }

    /// O `Board` da build 30, só a leitura.
    private struct Build30Board: Decodable {
        let formatVersion: Int
        let items: [Build30Item]
        let freeTexts: [BoardFreeText]
        let ink: [InkStroke]
        let connectors: [BoardConnector]

        private enum CodingKeys: String, CodingKey { case formatVersion, items, freeTexts, ink, connectors }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            formatVersion = try container.decode(Int.self, forKey: .formatVersion)
            items = try container.decode([Build30Item].self, forKey: .items)
            freeTexts = try container.decodeIfPresent([BoardFreeText].self, forKey: .freeTexts) ?? []
            ink = try container.decodeIfPresent([InkStroke].self, forKey: .ink) ?? []
            connectors = try container.decodeIfPresent([BoardConnector].self, forKey: .connectors) ?? []
        }
    }

    /// A conferência que a build 30 faz antes de decodificar (`Board.futureFormatVersion(in:)` da tag): versão maior que a dela é
    /// recusada como "mural de uma versão mais nova".
    private func build30Refuses(_ data: Data) -> Bool {
        struct Probe: Decodable { let formatVersion: Int }
        guard let probe = try? JSONDecoder().decode(Probe.self, from: data) else { return false }
        return probe.formatVersion > build30FormatVersion
    }

    /// O lugar do Mapas grava a origem (`AppLinkSnapshot.map`, formato 23), e a tabela e a função são tipos novos (formatos 24 e 25): a
    /// build 30 perderia os três ao regravar, e por isso recusa o mural.
    private func isBeyondBuild30(_ board: Board) -> Bool {
        board.items.contains { $0.appLink?.map != nil || $0.kind == .table || $0.kind == .plot }
    }

    /// Decodifica `data` com o tipo da build 30 e confere que ela vê os mesmos cartões, textos, posições e recursos que `board` tem.
    /// Só o lugar do Mapas, a tabela e a função a fazem recusar o mural.
    private func expectBuild30Reads(_ data: Data, matches board: Board, _ name: String) throws {
        #expect(build30Refuses(data) == isBeyondBuild30(board), "\(name): a build 30 recusa o mural (versão \(board.formatVersion))?")
        let old = try decoder().decode(Build30Board.self, from: data)
        #expect(old.formatVersion == board.formatVersion && old.items.count == board.items.count, "\(name)")
        for (legacy, current) in zip(old.items, board.items) {
            #expect(legacy.id == current.id && legacy.kind == current.kind && legacy.title == current.title, "\(name): \(current.title)")
            #expect(legacy.parentID == current.parentID && legacy.position == current.position, "\(name): \(current.title)")
            #expect(legacy.fileName == current.fileName && legacy.text == current.text && legacy.caption == current.caption, "\(name)")
            #expect(legacy.checklist == current.checklist && legacy.stickyColor == current.stickyColor, "\(name)")
            #expect(legacy.link == current.link && legacy.reminder == current.reminder && legacy.music == current.music, "\(name)")
            #expect(legacy.contact == current.contact && legacy.fileReference == current.fileReference, "\(name)")
            #expect(legacy.appLink == current.appLink && legacy.colorTag == current.colorTag && legacy.tags == current.tags, "\(name)")
            #expect(legacy.highlights == current.highlights && legacy.attachments == current.attachments, "\(name)")
            #expect(legacy.folderPosition == current.folderPosition && legacy.size == current.size, "\(name)")
            #expect(legacy.keySentences == current.keySentences && legacy.imageMetadata == current.imageMetadata, "\(name)")
        }
        #expect(old.freeTexts == board.freeTexts && old.ink == board.ink && old.connectors == board.connectors, "\(name)")
    }

    @Test(
        "a build 30 só recusa o board.json com lugar do Mapas, tabela ou função; nos outros vê os mesmos cartões",
        arguments: RoundTripSample.all)
    func build30ReadsWhatThisBranchWrites(_ sample: RoundTripSample) throws {
        try expectBuild30Reads(encoder().encode(sample.board), matches: sample.board, sample.name)
    }

    @Test("o título dado pela pessoa vai numa chave que a build 30 ignora, e só é gravado quando é verdadeiro")
    func titleSetByUserIsAnExtraKey() throws {
        let plain = BoardItem(kind: .image, title: "Foto", fileName: "a.png")
        var named = plain
        named.titleSetByUser = true
        let plainJSON = String(decoding: try encoder().encode(Board(items: [plain])), as: UTF8.self)
        let namedJSON = String(decoding: try encoder().encode(Board(items: [named])), as: UTF8.self)
        #expect(!plainJSON.contains("titleSetByUser"), "a chave nova aparece em cartão que não a usa")
        #expect(namedJSON.contains(#""titleSetByUser":true"#))
        // A versão do formato não sobe por causa dela: a build 30 continua abrindo o mural.
        #expect(Board(items: [named]).formatVersion == Board(items: [plain]).formatVersion)
        #expect(try decoder().decode(Build30Board.self, from: Data(namedJSON.utf8)).items.first?.title == "Foto")
    }

    @Test(
        "o mural com diagrama grava a versão 20 e a build 30 o recusa; sem diagrama, só o lugar do Mapas, a tabela e a função passam da 19",
        arguments: RoundTripSample.all)
    func diagramsMapPlacesAndTablesAreAllBuild30Refuses(_ sample: RoundTripSample) throws {
        #expect(
            (sample.board.formatVersion > build30FormatVersion) == isBeyondBuild30(sample.board),
            "\(sample.name): grava a versão \(sample.board.formatVersion)")
        let withDiagram = Board(
            items: sample.board.items, freeTexts: sample.board.freeTexts, ink: sample.board.ink, connectors: sample.board.connectors,
            diagrams: [BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))])
        let data = try encoder().encode(withDiagram)
        #expect(
            withDiagram.formatVersion > build30FormatVersion && build30Refuses(data),
            "\(sample.name): com diagrama, a build 30 tem de recusar")
        // E a versão gravada com diagrama é a mesma que o conteúdo exige: não sobe por outra razão.
        #expect(withDiagram.formatVersion == max(sample.board.formatVersion, Board.diagramsFormatVersion), "\(sample.name)")
        let back = try decoder().decode(Board.self, from: data)
        #expect(back == withDiagram, "\(sample.name): o mural com diagrama não volta igual")
    }
}
