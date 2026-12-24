import Foundation
import Observation

/// Estado da folha de busca de livros. Espera a pessoa parar de digitar, cancela a busca anterior e não guarda histórico:
/// a consulta só existe enquanto a folha está aberta.
@MainActor @Observable
final class BookSearchModel {
    enum Phase: Equatable {
        case idle, searching, results, empty
        case failed(BookSearchError)
    }

    /// Menos letras que isto não dispara busca.
    static let minimumTermLength = 2
    /// A espera, depois da última tecla, antes de buscar.
    static let defaultDebounce = Duration.milliseconds(350)

    var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    var selectedID: BookSearchResult.ID?
    private(set) var phase: Phase = .idle
    /// A lista na tela. Fica enquanto a próxima busca roda ou se ela falha: a pessoa ainda pode escolher o que já estava ali.
    private(set) var results: [BookSearchResult] = []

    @ObservationIgnored private let provider: any BookSearchProviding
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    init(provider: any BookSearchProviding = OpenLibraryBookSearch(), debounce: Duration = BookSearchModel.defaultDebounce) {
        self.provider = provider
        self.debounce = debounce
    }

    isolated deinit { searchTask?.cancel() }

    /// Catálogo ativo nesta folha (Open Library na Rota B; Apple Books na Rota A).
    var source: BookSearchSource { provider.source }

    var selected: BookSearchResult? { results.first { $0.id == selectedID } }

    /// A mensagem de erro da fase atual, se houver.
    var statusMessage: String? {
        if case .failed(let error) = phase { error.message(for: provider.source) } else { nil }
    }

    /// Return no campo: devolve o livro só quando já há um escolhido à vista. Sem escolha, seleciona o primeiro (a prévia
    /// aparece) e espera outro Return; nunca adiciona sem a pessoa ver.
    func returnPressed() -> BookSearchResult? {
        if let selected { return selected }
        if phase != .searching, let first = results.first { selectedID = first.id }
        return nil
    }

    /// Para a busca em andamento (ao fechar a folha).
    func stop() {
        searchTask?.cancel()
        searchTask = nil
    }

    /// Espera a busca pedida até aqui terminar (testes).
    func settle() async {
        await searchTask?.value
    }

    private func queryChanged() {
        searchTask?.cancel()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= Self.minimumTermLength else {
            searchTask = nil
            results = []
            selectedID = nil
            phase = .idle
            return
        }
        phase = .searching
        searchTask = Task { [weak self, provider, debounce] in
            do { try await Task.sleep(for: debounce) } catch { return }
            guard !Task.isCancelled else { return }
            do {
                let found = try await provider.search(term)
                guard !Task.isCancelled else { return }
                self?.received(found)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(error as? BookSearchError ?? .unreadable)
            }
        }
    }

    private func received(_ found: [BookSearchResult]) {
        results = found
        phase = found.isEmpty ? .empty : .results
        // A escolha some quando a lista nova não a traz mais.
        if let selectedID, !found.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
}
