import Foundation
import StretchText
import Testing

@testable import MuralKit

/// A escolha de dobra por nota mora no `view-state.json`, que a versão anterior do app também lê e grava: a chave nova não pode
/// mudar os bytes de quem não escolheu nada, nem impedir a versão anterior de ler o arquivo.
@Suite("Escolha de dobra por nota no estado de visualização")
struct BoardWorkspaceFoldOverridesTests {
    private static let ids = (0..<3).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    /// Um estado com tudo o que a versão anterior já conhecia preenchido.
    private static func state(foldOverrides: [UUID: Bool] = [:]) -> BoardWorkspaceState {
        BoardWorkspaceState(
            contentRevision: 4,
            path: [.item(ids[0])],
            readingPositions: [ids[0]: .item(itemID: ids[0], visibleContentY: 30)],
            openStretches: [ids[1]: OpenStretchMemory(source: "Uma. Duas.", openIDs: [StretchID(path: [0])].compactMap { $0 })],
            themePalette: "warm",
            foldOverrides: foldOverrides)
    }

    @Test("Estado gravado antes da chave abre sem escolhas")
    func oldStateWithoutKeyDecodesEmpty() throws {
        let data = try Self.encoder().encode(LegacyWorkspaceState(Self.state()))
        let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: data)
        #expect(decoded.foldOverrides.isEmpty)
        #expect(decoded == Self.state())
    }

    @Test("Lixo na chave perde só as escolhas, e o resto do estado continua")
    func garbageLosesOnlyTheChoices() throws {
        let data = try Self.encoder().encode(Self.state(foldOverrides: [Self.ids[2]: false]))
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for garbage: Any in [42, "nao", ["chave": true], [Self.ids[2].uuidString], ["nao-e-uuid", true], [Self.ids[2].uuidString, "sim"]] {
            object["foldOverrides"] = garbage
            let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: JSONSerialization.data(withJSONObject: object))
            #expect(decoded.foldOverrides.isEmpty, "\(garbage)")
            #expect(decoded == Self.state(), "\(garbage)")
        }
    }

    @Test("As escolhas fazem a viagem de ida e volta, ligadas e desligadas")
    func choicesRoundTrip() throws {
        let state = Self.state(foldOverrides: [Self.ids[0]: false, Self.ids[2]: true])
        let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: Self.encoder().encode(state))
        #expect(decoded.foldOverrides == [Self.ids[0]: false, Self.ids[2]: true])
        #expect(decoded == state)
    }

    @Test("Sem escolha, os bytes são os mesmos que a versão anterior grava")
    func bytesWithoutChoicesMatchTheOldType() throws {
        let state = Self.state()
        #expect(try Self.encoder().encode(state) == Self.encoder().encode(LegacyWorkspaceState(state)))
    }

    @Test("A versão anterior lê o arquivo novo, com escolhas, sem erro e sem perder o resto")
    func oldTypeReadsTheNewFile() throws {
        let data = try Self.encoder().encode(Self.state(foldOverrides: [Self.ids[0]: false]))
        let old = try JSONDecoder().decode(LegacyWorkspaceState.self, from: data)
        #expect(old == LegacyWorkspaceState(Self.state()))
    }

    @Test("A validação tira a escolha de um cartão apagado e mantém a dos que existem")
    func validationDropsChoicesOfDeletedCards() {
        let note = BoardItem(kind: .text, title: "Nota", text: "Uma frase. Outra frase.")
        let list = BoardItem(
            kind: .checklist, title: "Lista", checklist: ChecklistDocument(title: "Lista", intro: "Abre. Fecha.", sections: []))
        let missing = UUID()
        let state = BoardWorkspaceState(foldOverrides: [note.id: false, list.id: true, missing: false])
        let result = state.canonicalized(for: Board(items: [note, list]))
        #expect(result.state.foldOverrides == [note.id: false, list.id: true])
        #expect(result.issues == [.removedFoldOverride(missing)])
    }
}

/// Cópia do `BoardWorkspaceState` de `d84f2601` (antes da escolha de dobra por nota), com outro nome: é o que a versão anterior
/// do app lê e grava.
private struct LegacyWorkspaceState: Codable, Equatable {
    var schemaVersion: Int
    var contentRevision: Int
    var canvas: CanvasWorkspaceState
    var path: [WorkspaceDestination]
    var filter: WorkspaceFilter?
    var readingPositions: [UUID: ReadingPosition]
    var openStretches: [UUID: OpenStretchMemory]
    var themePalette: String?

    /// O mesmo estado, sem o que a versão anterior não conhece.
    init(_ state: BoardWorkspaceState) {
        self.init(
            schemaVersion: state.schemaVersion, contentRevision: state.contentRevision, canvas: state.canvas, path: state.path,
            filter: state.filter, readingPositions: state.readingPositions, openStretches: state.openStretches,
            themePalette: state.themePalette)
    }

    init(
        schemaVersion: Int, contentRevision: Int, canvas: CanvasWorkspaceState, path: [WorkspaceDestination],
        filter: WorkspaceFilter?, readingPositions: [UUID: ReadingPosition], openStretches: [UUID: OpenStretchMemory],
        themePalette: String?
    ) {
        self.schemaVersion = schemaVersion
        self.contentRevision = contentRevision
        self.canvas = canvas
        self.path = path
        self.filter = filter
        self.readingPositions = readingPositions
        self.openStretches = openStretches
        self.themePalette = themePalette
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, contentRevision, canvas, path, filter, readingPositions, openStretches, themePalette
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            contentRevision: try container.decode(Int.self, forKey: .contentRevision),
            canvas: try container.decode(CanvasWorkspaceState.self, forKey: .canvas),
            path: try container.decode([WorkspaceDestination].self, forKey: .path),
            filter: try container.decodeIfPresent(WorkspaceFilter.self, forKey: .filter),
            readingPositions: try container.decode([UUID: ReadingPosition].self, forKey: .readingPositions),
            openStretches: try container.decodeIfPresent([UUID: OpenStretchMemory].self, forKey: .openStretches) ?? [:],
            themePalette: (try? container.decodeIfPresent(String.self, forKey: .themePalette)) ?? nil)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(contentRevision, forKey: .contentRevision)
        try container.encode(canvas, forKey: .canvas)
        try container.encode(path, forKey: .path)
        try container.encodeIfPresent(filter, forKey: .filter)
        try Self.encodeFlat(readingPositions, into: &container, forKey: .readingPositions)
        try Self.encodeFlat(openStretches, into: &container, forKey: .openStretches)
        try container.encodeIfPresent(themePalette, forKey: .themePalette)
    }

    private static func encodeFlat<Value: Encodable>(
        _ dictionary: [UUID: Value], into container: inout KeyedEncodingContainer<CodingKeys>, forKey key: CodingKeys
    ) throws {
        var list = container.nestedUnkeyedContainer(forKey: key)
        for (id, value) in dictionary.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            try list.encode(id)
            try list.encode(value)
        }
    }
}
