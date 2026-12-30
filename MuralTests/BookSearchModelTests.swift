import Foundation
import Testing

@testable import Mural

@MainActor
@Suite("BookSearchModel")
struct BookSearchModelTests {
    private var samples: [BookSearchResult] { FakeBookSearch.samples }

    /// Espera até 2 s por uma condição que depende de outro ator (o falso).
    private func waitUntil(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<400 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    @Test("a espera padrão depois da última tecla é de 350 ms")
    func defaultDebounce() {
        #expect(BookSearchModel.defaultDebounce == .milliseconds(350))
    }

    @Test("o modelo usa Apple Books quando nenhum catálogo é injetado")
    func defaultProvider() {
        #expect(BookSearchModel().source == .appleBooks)
    }

    @Test("a busca só sai depois da espera: antes dela, nada foi pedido")
    func waitsBeforeSearching() async {
        let fake = FakeBookSearch()
        let model = BookSearchModel(provider: fake, debounce: .seconds(60))
        model.query = "dom casmurro"
        #expect(model.phase == .searching)
        for _ in 0..<5 { await Task.yield() }
        #expect(await fake.terms.isEmpty)
        model.stop()
    }

    @Test("digitar de novo antes do fim da espera pede só a última consulta")
    func onlyLastQueryIsSent() async {
        let fake = FakeBookSearch()
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "do"
        model.query = "dom"
        model.query = "  dom c  "
        await model.settle()
        #expect(await fake.terms == ["dom c"])
        #expect(model.phase == .results)
        #expect(model.results == samples)
    }

    @Test("consulta com menos de 2 letras não dispara busca e limpa a lista")
    func shortQueryDoesNotSearch() async {
        let fake = FakeBookSearch()
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "d"
        #expect(model.phase == .idle)
        model.query = " d "
        await model.settle()
        #expect(await fake.terms.isEmpty)

        model.query = "dom"
        await model.settle()
        model.selectedID = samples[0].id
        #expect(model.results.count == 3)
        model.query = "d"
        await model.settle()
        #expect(model.phase == .idle)
        #expect(model.results.isEmpty)
        #expect(model.selectedID == nil)
        #expect(await fake.terms == ["dom"])
    }

    @Test("a busca anterior é cancelada e a resposta dela não aparece")
    func previousSearchIsCancelled() async {
        let fake = FakeBookSearch(delay: .seconds(30))
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        #expect(await waitUntil { await fake.terms.count == 1 })
        await fake.setDelay(.zero)
        await fake.setResults([samples[1]])
        model.query = "domx"
        await model.settle()
        #expect(await fake.terms == ["dom", "domx"])
        #expect(await fake.finishedTerms == ["domx"])
        #expect(model.results == [samples[1]])
        #expect(model.phase == .results)
    }

    @Test("apagar a consulta com uma busca em andamento não deixa a resposta atrasada aparecer")
    func clearingCancelsInFlightSearch() async {
        let fake = FakeBookSearch(delay: .seconds(30))
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        #expect(await waitUntil { await fake.terms.count == 1 })
        model.query = ""
        await model.settle()
        #expect(model.phase == .idle)
        #expect(model.results.isEmpty)
        #expect(await fake.finishedTerms.isEmpty)
    }

    @Test("erro da loja vira fase de falha com mensagem; a lista anterior continua")
    func failureKeepsList() async {
        let fake = FakeBookSearch()
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        await model.settle()
        #expect(model.statusMessage == nil)

        for error in [BookSearchError.offline, .rateLimited, .unreadable] {
            await fake.setFailure(error)
            model.query += "x"
            await model.settle()
            #expect(model.phase == .failed(error))
            #expect(model.statusMessage == error.message)
            #expect(model.results == samples)
        }
        await fake.setFailure(nil)
        model.query += "x"
        await model.settle()
        #expect(model.phase == .results)
        #expect(model.statusMessage == nil)
    }

    @Test("erro sem lista anterior deixa a lista vazia")
    func failureWithoutList() async {
        let fake = FakeBookSearch(failure: .rateLimited)
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        await model.settle()
        #expect(model.phase == .failed(.rateLimited))
        #expect(model.results.isEmpty)
    }

    @Test("lista vazia da loja vira a fase vazio")
    func emptyResult() async {
        let model = BookSearchModel(provider: FakeBookSearch(results: []), debounce: .zero)
        model.query = "asdfgh"
        await model.settle()
        #expect(model.phase == .empty)
        #expect(model.results.isEmpty)
    }

    @Test("a escolha some quando a lista nova não traz mais o livro")
    func selectionDropsWhenMissing() async {
        let fake = FakeBookSearch()
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        await model.settle()
        model.selectedID = samples[0].id
        #expect(model.selected == samples[0])

        await fake.setResults([samples[0]])
        model.query = "dom c"
        await model.settle()
        #expect(model.selected == samples[0])

        await fake.setResults([samples[1]])
        model.query = "dom ca"
        await model.settle()
        #expect(model.selectedID == nil)
        #expect(model.selected == nil)
    }

    @Test("Return sem escolha só seleciona o primeiro; o seguinte devolve o livro")
    func returnKey() async {
        let model = BookSearchModel(provider: FakeBookSearch(), debounce: .zero)
        #expect(model.returnPressed() == nil)
        model.query = "dom"
        await model.settle()
        #expect(model.returnPressed() == nil)
        #expect(model.selectedID == samples[0].id)
        #expect(model.returnPressed() == samples[0])
    }
}
