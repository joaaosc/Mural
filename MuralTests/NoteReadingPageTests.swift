import MuralKit
import StretchText
import Testing

@testable import Mural

/// A página de leitura da nota: os trechos que a busca abre e fecha.
@MainActor
@Suite("Página de leitura da nota")
struct NoteReadingPageTests {
    static let source = """
        A primeira frase do primeiro bloco. A segunda frase do primeiro bloco.

        A primeira frase do segundo bloco. A segunda frase do segundo bloco.

        A primeira frase do terceiro bloco. A segunda frase do terceiro bloco.
        """

    static func freshState() -> (state: StretchState, ids: [StretchID]) {
        let result = NoteFolding.fold(source, record: nil)
        return (StretchState(document: result.document), result.document.stretchIDs)
    }

    @Test("A busca abre os parágrafos que atinge e os fecha quando deixa de atingi-los")
    func opensAndClosesWhatTheSearchReaches() {
        let (initial, ids) = Self.freshState()
        var state = initial
        #expect(ids.count == 3)
        var opened = SearchOpenedStretches()

        opened.sync(&state, with: [ids[1]])
        #expect(state.openIDs == [ids[1]])
        #expect(opened.ids == [ids[1]])

        // O achado andou para outro parágrafo: o primeiro fecha, o segundo abre.
        opened.sync(&state, with: [ids[2]])
        #expect(state.openIDs == [ids[2]])
        #expect(opened.ids == [ids[2]])

        // Busca esvaziada: tudo volta dobrado.
        opened.sync(&state, with: [])
        #expect(state.openIDs.isEmpty)
        #expect(opened.ids.isEmpty)
    }

    @Test("O que a pessoa abriu continua dela: a busca não o fecha depois")
    func personOpenedStretchesStay() {
        let (initial, ids) = Self.freshState()
        var state = initial
        state.toggle(ids[0])
        var opened = SearchOpenedStretches()

        opened.sync(&state, with: [ids[0], ids[1]])
        #expect(state.openIDs == [ids[0], ids[1]])
        #expect(opened.ids == [ids[1]], "só o que a busca abriu fica na conta dela")

        opened.sync(&state, with: [])
        #expect(state.openIDs == [ids[0]])
    }

    @Test("Um trecho que a pessoa fechou de novo durante a busca não é reaberto sem um pedido novo")
    func personClosingDuringSearch() {
        let (initial, ids) = Self.freshState()
        var state = initial
        var opened = SearchOpenedStretches()
        opened.sync(&state, with: [ids[1]])
        state.toggle(ids[1])
        #expect(state.openIDs.isEmpty)

        // A mesma lista de trechos não chama `sync` de novo (a view só reage quando ela muda); se chamar, reabre.
        opened.sync(&state, with: [])
        #expect(state.openIDs.isEmpty)
        #expect(opened.ids.isEmpty)
    }

    @Test("Trecho que não existe mais no documento é ignorado, sem derrubar nem ficar na conta")
    func unknownIDsAreIgnored() throws {
        var state = Self.freshState().state
        var opened = SearchOpenedStretches()
        let missing = try #require(StretchID(path: [42]))
        opened.sync(&state, with: [missing])
        #expect(state.openIDs.isEmpty)
        #expect(opened.ids.isEmpty)
    }
}
