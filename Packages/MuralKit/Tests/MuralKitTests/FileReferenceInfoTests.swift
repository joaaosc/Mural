import Foundation
import Testing

@testable import MuralKit

@Suite("Cartão de referência a arquivo e cartão de áudio no formato 18")
struct FileReferenceInfoTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000.25)

    private static func full(displayName: String = "Relatório.zip", byteCount: Int64? = 1_234) -> FileReferenceInfo {
        FileReferenceInfo(
            displayName: displayName, byteCount: byteCount, typeIdentifier: "public.zip-archive", isDirectory: true,
            bookmark: Data([1, 2, 3]), path: "/Users/fulana/Relatório.zip", isMissing: true)
    }

    private static func referenceItem(_ reference: FileReferenceInfo) -> BoardItem {
        BoardItem(kind: .fileReference, title: reference.displayName, createdAt: date, fileReference: reference)
    }

    /// O mesmo codificador do `board.json` do repositório: chaves em ordem e datas em segundos desde 2001.
    private static func repositoryJSON(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func decodeRepositoryJSON<Value: Decodable>(_ type: Value.Type, from text: String) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            Date(timeIntervalSinceReferenceDate: try decoder.singleValueContainer().decode(Double.self))
        }
        return try decoder.decode(type, from: Data(text.utf8))
    }

    /// Um mural só com uma nota com cor (versão 4), como as builds anteriores à 18 o gravavam.
    private static let legacyNoteJSON = #"""
        {"formatVersion":4,"items":[{"colorTag":"blue","createdAt":800000002.25,\#
        "id":"00000000-0000-4000-8000-000000000003","kind":"text","position":{"x":300.5,"y":120},\#
        "text":"Texto da nota","title":"Nota"}]}
        """#

    // MARK: Codificação

    @Test("Ida e volta pelo JSON mantém tudo; só o nome é obrigatório e o que falta (ou é falso) fica de fora")
    func codingRoundTrip() throws {
        let full = Self.full()
        #expect(try JSONDecoder().decode(FileReferenceInfo.self, from: JSONEncoder().encode(full)) == full)

        let minimal = FileReferenceInfo(displayName: "Pasta")
        #expect(try Self.repositoryJSON(minimal) == #"{"displayName":"Pasta"}"#)
        #expect(try Self.decodeRepositoryJSON(FileReferenceInfo.self, from: #"{"displayName":"Pasta","novo":1}"#) == minimal)
        #expect(throws: DecodingError.self) { try Self.decodeRepositoryJSON(FileReferenceInfo.self, from: #"{"path":"/x"}"#) }

        let item = Self.referenceItem(full)
        #expect(try Self.decodeRepositoryJSON(BoardItem.self, from: Self.repositoryJSON(item)) == item)
    }

    @Test("As chaves do JSON de uma referência cheia são a união das compartilhadas e das locais, sem repetir nenhuma")
    func keySetsCoverTheType() throws {
        let data = try JSONEncoder().encode(Self.full())
        let keys = Set(try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys)
        #expect(keys == SharedFieldPolicy.sharedFileReferenceKeys.union(SharedFieldPolicy.localFileReferenceKeys))
        #expect(SharedFieldPolicy.sharedFileReferenceKeys.isDisjoint(with: SharedFieldPolicy.localFileReferenceKeys))
        #expect(SharedFieldPolicy.localFileReferenceKeys == ["bookmark", "path", "isMissing"])
    }

    @Test("A identidade é nome, tamanho e tipo; o marcador e o caminho não contam")
    func dedupeKey() {
        var other = Self.full()
        other.bookmark = nil
        other.path = "/outro/lugar"
        other.isMissing = false
        #expect(other.dedupeKey == Self.full().dedupeKey)
        #expect(Self.full().dedupeKey == "Relatório.zip|1234|public.zip-archive")
        #expect(FileReferenceInfo(displayName: "Pasta", isDirectory: true).dedupeKey == "Pasta|-1|")
    }

    // MARK: Partes locais

    @Test("shared tira o marcador, o caminho e o não encontrado, e mantém nome, tamanho, tipo e pasta")
    func sharedDropsLocalParts() throws {
        let shared = try #require(SharedFieldPolicy.shared(Self.referenceItem(Self.full())).fileReference)
        #expect(shared.bookmark == nil && shared.path == nil && !shared.isMissing)
        #expect(shared.displayName == "Relatório.zip" && shared.byteCount == 1_234)
        #expect(shared.typeIdentifier == "public.zip-archive" && shared.isDirectory)
    }

    @Test("O cartão que chega mantém as partes locais deste Mac pelo id, mesmo com o tamanho mudado (arquivo editado)")
    func preservingLocalFieldsKeepsBookmarkByID() throws {
        let local = Self.referenceItem(Self.full())
        let incoming = SharedFieldPolicy.shared(local)

        let kept = try #require(SharedFieldPolicy.preservingLocalFields(of: local, in: incoming).fileReference)
        #expect(kept == Self.full())

        let otherTarget = SharedFieldPolicy.shared(Self.referenceItem(Self.full(byteCount: 9)))
        let edited = try #require(SharedFieldPolicy.preservingLocalFields(of: local, in: otherTarget).fileReference)
        #expect(edited.bookmark == Data([1, 2, 3]) && edited.path == "/Users/fulana/Relatório.zip" && edited.isMissing)
        #expect(edited.byteCount == 9, "os campos compartilhados são os de quem chegou")
    }

    @Test("Leitura recusa valores absurdos: caminho com .., tamanho negativo, tipo sem ponto ou enorme")
    func decodingSanitizes() throws {
        func decode(_ json: String) throws -> FileReferenceInfo {
            try JSONDecoder().decode(FileReferenceInfo.self, from: Data(json.utf8))
        }
        let bad = try decode(#"{"displayName":"a","path":"/Users/x/../../etc","byteCount":-5,"typeIdentifier":"semponto"}"#)
        #expect(bad.path == nil && bad.byteCount == nil && bad.typeIdentifier == nil)
        let huge = try decode(#"{"displayName":"a","typeIdentifier":"\#(String(repeating: "a.", count: 600))"}"#)
        #expect(huge.typeIdentifier == nil)
        let good = try decode(#"{"displayName":"a","path":"/Users/x/a..b","byteCount":0,"typeIdentifier":"public.zip-archive"}"#)
        #expect(good.path == "/Users/x/a..b" && good.byteCount == 0 && good.typeIdentifier == "public.zip-archive")
    }

    @Test("A importação de um pacote e a cópia para outras pessoas não levam o marcador nem o caminho")
    func importAndShareExportDropLocalParts() throws {
        let board = Board(items: [Self.referenceItem(Self.full())])
        let imported = try BoardImportNormalizer.normalize(board, itemsURL: FileManager.default.temporaryDirectory)
        let normalized = try #require(imported.items.first?.fileReference)
        #expect(normalized.bookmark == nil && normalized.path == nil && !normalized.isMissing)
        #expect(normalized.displayName == "Relatório.zip")

        let exported = try #require(
            try BoardShareExporter.sharedItem(board.items[0], embedded: [], sizes: [:], now: Self.date).fileReference)
        #expect(exported.bookmark == nil && exported.path == nil && !exported.isMissing)
        #expect(exported.byteCount == 1_234)
    }

    // MARK: Versão do formato

    @Test("Referência e áudio exigem a versão 18, também no iCloud")
    func newKindsRequireTheirVersion() {
        #expect(Board.integrationsFormatVersion == 18)
        let reference = Board(items: [Self.referenceItem(Self.full())])
        #expect(reference.formatVersion == Board.integrationsFormatVersion)
        #expect(reference.syncFormatVersion == Board.integrationsFormatVersion)
        let audio = Board(items: [BoardItem(kind: .audio, title: "Gravação", fileName: "a.m4a")])
        #expect(audio.requiredFormatVersion == Board.integrationsFormatVersion)
        #expect(ItemKind.audio.storesFile && !ItemKind.fileReference.storesFile)
    }

    @Test("Mural sem os tipos novos grava os mesmos bytes de antes; com a referência sobe para 18 e, sem ela, volta")
    func boardWithoutNewKindsKeepsBytesAndVersion() throws {
        let legacy = try Self.decodeRepositoryJSON(Board.self, from: Self.legacyNoteJSON)
        #expect(legacy.requiredFormatVersion == 4)
        #expect(try Self.repositoryJSON(legacy) == Self.legacyNoteJSON)

        var board = legacy
        let reference = Self.referenceItem(FileReferenceInfo(displayName: "a.zip"))
        board.items.append(reference)
        board.formatVersion = board.requiredFormatVersion
        #expect(board.formatVersion == 18)

        board.items.removeAll { $0.id == reference.id }
        board.formatVersion = board.requiredFormatVersion
        #expect(try Self.repositoryJSON(board) == Self.legacyNoteJSON)
    }

    // MARK: Pacote

    @Test("Pacote recusa referência com arquivo de mídia, nome longo demais ou campo de referência em outro tipo")
    func packageValidation() async throws {
        let items = try temporaryItems()
        defer { try? FileManager.default.removeItem(at: items.deletingLastPathComponent()) }
        let service = BoardPortablePackageService()
        try await service.validateBoard(Board(items: [Self.referenceItem(Self.full())]), itemsURL: items)

        var withFile = Self.referenceItem(Self.full())
        withFile.fileName = "x.zip"
        var longName = Self.referenceItem(Self.full(displayName: String(repeating: "a", count: 256)))
        longName.title = "a"
        let stray = BoardItem(kind: .sticky, title: "p", fileReference: FileReferenceInfo(displayName: "a"))
        for item in [withFile, longName, stray] {
            await #expect(throws: BoardPortablePackageError.invalidFileReference(item.id)) {
                try await service.validateBoard(Board(items: [item]), itemsURL: items)
            }
        }
    }

    private func temporaryItems() throws -> URL {
        let items = FileManager.default.temporaryDirectory.appendingPathComponent("MuralFileRef-\(UUID().uuidString)/Items")
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        return items
    }
}
