import MuralSearch
import Observation

/// O estado do Abrir Rápido (⌘K): o que está listado, o texto digitado, a linha escolhida e o que acontece ao confirmar. Não
/// conhece janela nem mural: quem o abre entrega as linhas (`present`), então dá para testá-lo sozinho.
@MainActor
@Observable
final class QuickOpenModel {
    /// Uma linha da lista já filtrada, com as letras que casaram para realçar.
    struct Row: Identifiable {
        let item: QuickOpenItem
        let positions: [Int]
        var id: String { item.id }
    }

    /// Quantas linhas a lista mostra: o bastante para rolar um pouco, e o teto do custo de desenhar.
    static let resultLimit = 30

    private(set) var isPresented = false
    private(set) var rows: [Row] = []
    /// A linha que ↩ abre. Sempre dentro de `rows` quando há linhas.
    private(set) var selection = 0
    /// Sobe a cada abertura; o campo atende o pedido de teclado (e o repete quando o painel assenta).
    private(set) var focusRequest = 0

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            refilter()
        }
    }

    /// Avisado ao fechar, seja por Esc, clique fora ou confirmação: devolve o teclado ao mural.
    @ObservationIgnored var onClose: (@MainActor () -> Void)?
    @ObservationIgnored private var items: [QuickOpenItem] = []
    @ObservationIgnored private var candidates: [FuzzyMatch.Candidate] = []

    func present(_ items: [QuickOpenItem]) {
        self.items = items
        candidates = items.map(\.candidate)
        query = ""
        refilter()
        isPresented = true
        focusRequest += 1
    }

    /// Fecha sem abrir nada.
    func dismiss() {
        guard isPresented else { return }
        close()
        onClose?()
    }

    func moveSelection(by delta: Int) {
        guard !rows.isEmpty else { return }
        // Dá a volta nas pontas, como as listas de comando.
        selection = ((selection + delta) % rows.count + rows.count) % rows.count
    }

    func activateSelected() {
        activate(at: selection)
    }

    /// Fecha e executa a linha. A ação roda depois de o painel fechar: ela pode abrir folha, trocar de mural ou mexer no foco.
    func activate(at position: Int) {
        guard isPresented, rows.indices.contains(position) else { return }
        let action = rows[position].item.action
        close()
        onClose?()
        action()
    }

    private func close() {
        isPresented = false
        items = []
        candidates = []
        rows = []
        selection = 0
        query = ""
    }

    private func refilter() {
        let ranked = FuzzyMatch.rank(candidates, query: FuzzyMatch.Query(query), limit: Self.resultLimit)
        rows = ranked.map { Row(item: items[$0.index], positions: $0.match.positions) }
        selection = 0
    }
}
