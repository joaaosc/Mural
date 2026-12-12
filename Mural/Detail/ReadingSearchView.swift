import SwiftUI

/// A aba "Busca" do painel de leitura: o campo, o contador ("3 de 12") e a lista de achados com a página e o trecho de cada um.
struct ReadingSearchView: View {
    @Bindable var tools: ReadingTools

    /// O foco mora na MESMA view do campo; a de cima só pede (`ReadingTools.searchFocusRequest`).
    @FocusState private var isFieldFocused: Bool
    /// O último pedido de foco que este campo atendeu.
    @State private var handledFocusRequest = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // O campo e o contador são um bloco fixo sobre o vidro do painel; os achados rolam por baixo e se dissolvem nele.
        results
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    field
                    if tools.searchPhase != .idle {
                        Text(tools.searchSummary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // Texto no RÓTULO de um elemento só: é daqui que o teste lê "3 de 12".
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(tools.searchSummary)
                            .accessibilityIdentifier("reading-search-count")
                    }
                }
            }
            .onChange(of: tools.query) { _, text in tools.search(for: text) }
            // Roda também quando a aba aparece. O pedido pode chegar enquanto o painel ainda entra: o foco pedido durante a animação
            // não pega, então é pedido de novo depois que ela assenta.
            .task(id: tools.searchFocusRequest) {
                guard tools.searchFocusRequest != handledFocusRequest else { return }
                handledFocusRequest = tools.searchFocusRequest
                isFieldFocused = true
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard !Task.isCancelled else { return }
                isFieldFocused = true
            }
    }

    private var fieldPrompt: String {
        if tools.isBook { return String(localized: "Buscar no livro", comment: "Campo de busca do painel de leitura") }
        return tools.isNote
            ? String(localized: "Buscar na nota", comment: "Campo de busca do painel de leitura")
            : String(localized: "Buscar no documento", comment: "Campo de busca do painel de leitura")
    }

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(fieldPrompt, text: $tools.query)
                .textFieldStyle(.plain)
                .focused($isFieldFocused)
                // Return anda para o próximo achado, como no Preview; Esc limpa o texto (e, com o campo vazio, fecha o painel)
                // sem deixar o Esc chegar à página, que voltaria ao mural.
                .onSubmit { tools.nextResult() }
                .onExitCommand { tools.dismissSearch() }
                .accessibilityIdentifier("reading-search-field")
            if !tools.query.isEmpty {
                Button("Limpar busca", systemImage: "xmark.circle.fill") { tools.clearSearch() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("reading-search-clear")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        // Preenchimento, como o campo de busca da lista de murais: sobre o vidro do painel, vidro de novo não é nativo.
        .background(.fill.quaternary, in: .capsule)
        .padding(8)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(tools.results) { hit in
                        ReadingSearchRow(
                            hit: hit, place: tools.place(of: hit),
                            isCurrent: tools.currentResult == hit.id
                        ) {
                            tools.selectResult(hit.id)
                        }
                        .id(hit.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .dissolvesUnderFixedBars()
            // ⌘G e ⇧⌘G andam pela lista: o achado atual sempre fica à vista.
            .onChange(of: tools.currentResult) { _, index in
                guard let index else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { proxy.scrollTo(index, anchor: .center) }
            }
        }
    }
}
