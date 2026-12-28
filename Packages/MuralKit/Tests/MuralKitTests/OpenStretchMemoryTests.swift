import Foundation
import StretchText
import Testing

@testable import MuralKit

@Suite("Memória dos parágrafos abertos")
struct OpenStretchMemoryTests {
    static let body = "Primeira frase. Segunda frase.\n\nOutro bloco. Com duas frases."

    static func ids(_ paths: [Int]...) -> [StretchID] {
        paths.compactMap { StretchID(path: $0) }
    }

    @Test("Guarda os IDs em ordem e vale só para o mesmo texto")
    func matchesSource() {
        let memory = OpenStretchMemory(source: Self.body, openIDs: Self.ids([1], [0]))
        #expect(memory.openIDs == Self.ids([0], [1]))
        #expect(memory.matches(Self.body))
        #expect(!memory.matches(Self.body + " Mais."))
    }

    @Test("Estado salvo antes da memória existir abre com ela vazia")
    func decodesOldWorkspace() throws {
        let state = BoardWorkspaceState(readingPositions: [UUID(): .item(itemID: UUID(), visibleContentY: 3)])
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        json.removeValue(forKey: "openStretches")
        let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.openStretches.isEmpty)
        #expect(decoded.readingPositions == state.readingPositions)
    }

    @Test("A memória antiga preserva os abertos e a nova guarda só os recolhidos, mesmo quando todos estão fechados")
    func collapsedParagraphs() throws {
        let result = NoteFolding.fold(Self.body, record: nil)
        let ids = result.document.stretchIDs
        try #require(ids.count == 2)
        let old = OpenStretchMemory(source: Self.body, openIDs: [ids[1]])
        let data = try JSONEncoder().encode(old)
        #expect(try JSONDecoder().decode(OpenStretchMemory.self, from: data).collapsed(in: result) == [ids[0]])
        let note = BoardItem(kind: .text, title: "N", text: Self.body)
        let memory = OpenStretchMemory(source: Self.body, closedIDs: Set(ids))
        let state = BoardWorkspaceState(openStretches: [note.id: memory])
        let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: JSONEncoder().encode(state))
        let saved = try #require(decoded.canonicalized(for: Board(items: [note])).state.openStretches[note.id])
        #expect(saved.collapsed(in: result) == Set(ids))
        #expect(saved.collapsed(in: NoteFolding.unfolded(Self.body)).isEmpty)
        #expect(saved.collapsed(in: NoteFolding.fold(Self.body + " Outra.", record: nil)).isEmpty)
        let invalid = OpenStretchMemory(source: Self.body, closedIDs: Set(Self.ids([50])))
        #expect(invalid.collapsed(in: result).isEmpty)
    }

    @Test("Ida e volta pelo JSON")
    func roundTrip() throws {
        let state = BoardWorkspaceState(openStretches: [UUID(): OpenStretchMemory(source: Self.body, openIDs: Self.ids([1]))])
        #expect(try JSONDecoder().decode(BoardWorkspaceState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test("Validação mantém a memória válida e tira a de item apagado, texto mudado, post-it ou vazia")
    func validation() {
        let note = BoardItem(kind: .text, title: "N", text: Self.body)
        let edited = BoardItem(kind: .text, title: "E", text: Self.body + " Editado.")
        let sticky = BoardItem(kind: .sticky, title: "S", text: Self.body)
        let empty = BoardItem(kind: .text, title: "V", text: Self.body)
        let missing = UUID()
        let board = Board(items: [note, edited, sticky, empty])
        let open = OpenStretchMemory(source: Self.body, openIDs: Self.ids([0]))
        let state = BoardWorkspaceState(openStretches: [
            note.id: open, edited.id: open, sticky.id: open, missing: open,
            empty.id: OpenStretchMemory(source: Self.body, openIDs: []),
        ])
        let result = state.canonicalized(for: board)
        #expect(result.state.openStretches == [note.id: open])
        let expected = [edited.id, sticky.id, missing, empty.id].map(WorkspaceValidationIssue.removedOpenStretches)
        #expect(result.issues.count == expected.count)
        for issue in expected {
            #expect(result.issues.contains(issue))
        }
    }

    @Test("Decodificação limita e deduplica listas enormes e recupera o resto do estado quando há ID malformado")
    func decodingBoundsDuplicatesAndIsolatesMalformedIDs() throws {
        let note = BoardItem(kind: .text, title: "N", text: Self.body)
        let other = BoardItem(kind: .text, title: "O", text: Self.body)
        let position = ReadingPosition.item(itemID: note.id, visibleContentY: 120)
        let hash = KeySentenceRecord.hash(of: Self.body)

        // 1) Muitos "0" repetidos + profundidade excessiva são reduzidos sem explodir memória.
        let deep = Array(repeating: "0", count: OpenStretchMemory.maximumDepth + 5).joined(separator: ".")
        let repeated = Array(repeating: "0", count: 50_000) + [deep, "1"]
        let payload: [String: Any] = [
            "schemaVersion": BoardWorkspaceState.currentSchemaVersion,
            "contentRevision": 1,
            "canvas": ["confirmedZoom": 1.0, "anchor": ["logicalCenter": ["_0": ["x": 0, "y": 0]]]],
            "path": [],
            "readingPositions": [note.id.uuidString, try JSONSerialization.jsonObject(with: JSONEncoder().encode(position))],
            "openStretches": [
                note.id.uuidString, ["sourceHash": hash, "openIDs": [], "closedIDs": repeated],
                other.id.uuidString, ["sourceHash": hash, "openIDs": [], "closedIDs": ["-1", "abc"]],
            ],
            "themePalette": "warm",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try JSONDecoder().decode(BoardWorkspaceState.self, from: data)
        #expect(decoded.readingPositions[note.id] == position)
        #expect(decoded.themePalette == "warm")
        #expect(decoded.openStretches[note.id]?.closedIDs == Self.ids([0]))

        // Entrada só com IDs malformados vira vazia e é removida na validação, sem perder leitura nem tema.
        let validated = decoded.canonicalized(for: Board(items: [note, other])).state
        #expect(validated.openStretches[note.id]?.closedIDs == Self.ids([0]))
        #expect(validated.openStretches[other.id] == nil)
        #expect(validated.readingPositions[note.id] == position)
        #expect(validated.themePalette == "warm")
    }

    @Test("Memória com allIDs grava o complemento em openIDs para compatibilidade com build anterior e trata tudo recolhido")
    func backwardsCompatibleOpenIDsComplement() throws {
        let threeParagraphs = "Primeiro. Dois.\n\nSegundo. Dois.\n\nTerceiro. Dois."
        let result = NoteFolding.fold(threeParagraphs, record: nil)
        let all = result.document.stretchIDs
        try #require(all.count == 3)

        // Recolher apenas o segundo parágrafo mantém o primeiro e o terceiro em openIDs.
        let partial = OpenStretchMemory(source: threeParagraphs, closedIDs: [all[1]], allIDs: all)
        #expect(partial.closedIDs == [all[1]])
        #expect(partial.openIDs == [all[0], all[2]])
        #expect(partial.collapsed(in: result) == [all[1]])

        // Simulando a build anterior (ignora closedIDs e regrava só openIDs): volta preservando a escolha.
        let legacyRoundTrip = OpenStretchMemory(source: threeParagraphs, openIDs: partial.openIDs)
        #expect(legacyRoundTrip.collapsed(in: result) == [all[1]])

        // Recolher todos deixa openIDs vazio e preserva tudo recolhido via closedIDs.
        let allClosed = OpenStretchMemory(source: threeParagraphs, closedIDs: Set(all), allIDs: all)
        #expect(allClosed.openIDs.isEmpty)
        #expect(allClosed.closedIDs == all)
        #expect(allClosed.collapsed(in: result) == Set(all))
    }
}
