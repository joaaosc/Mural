import MuralKit
import SwiftUI

/// O campo único de busca no alto da barra lateral, com as fichas ativas logo abaixo. Esc limpa texto e fichas e devolve a lista.
struct SearchFieldView: View {
    let search: LibrarySearchModel
    /// Se o campo tem o teclado, para a barra trocar a lista pelas sugestões. O foco em si mora aqui, na mesma view do
    /// `TextField` (`fieldFocused`): passado de outra view, o foco do SwiftUI recusava o campo e o clique não o firmava.
    @Binding var isFocused: Bool
    @FocusState private var fieldFocused: Bool
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(SidebarMode.murals.searchPrompt, text: Bindable(search).query)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    // Esc no próprio campo, que é quem tem o teclado: sai da busca de uma vez, limpando texto e fichas e
                    // soltando o foco; a barra volta à lista de murais.
                    .onExitCommand {
                        search.clear()
                        fieldFocused = false
                    }
                    // O texto de exemplo do campo não conta como descrição: sem rótulo, o VoiceOver anuncia só "campo de texto".
                    .accessibilityLabel(SidebarMode.murals.searchPrompt)
                    .accessibilityIdentifier("sidebar-search")
                if !search.query.isEmpty || !search.tokens.isEmpty {
                    Button("Limpar busca", systemImage: "xmark.circle.fill") { search.clear() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sidebar-search-clear")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.fill.quaternary, in: .capsule)
            if !search.tokens.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(search.tokens) { token in
                        Button {
                            search.remove(token)
                        } label: {
                            SearchChip(token: token, tagColor: tagColor(of: token), isActive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Filtro \(token.title)")
                        .accessibilityHint("Remove o filtro")
                        .accessibilityIdentifier("search-token-\(token.kind.rawValue)-\(token.value)")
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .onChange(of: fieldFocused) { _, focused in isFocused = focused }
        // O campo sai da árvore com o foco (troca de modo da barra) sem disparar o `onChange` acima: sem isto a barra acharia
        // que ele ainda tem o teclado e mostraria as sugestões ao voltar ao modo Murais.
        .onDisappear { isFocused = false }
        // ⌥⌘F: atende o pedido quando ele chega e também quando o campo aparece depois dele (barra estava escondida ou no
        // modo Desenhar). Roda depois da view entrar na janela, quando o campo já pode receber o teclado.
        .task(id: tabs.searchFocusRequest) {
            guard tabs.searchFocusRequest > tabs.handledSearchFocusRequest else { return }
            tabs.handledSearchFocusRequest = tabs.searchFocusRequest
            fieldFocused = true
            // Com a barra entrando (animação de 0,25 s), o foco pedido no meio dela não pega e o teclado cai na primeira linha
            // da lista: pede de novo depois que a barra assenta. Sem animação, o campo já está focado e nada muda.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard !Task.isCancelled else { return }
            fieldFocused = true
        }
    }

    private func tagColor(of token: SearchToken) -> Color? {
        guard token.kind == .tag else { return nil }
        return tabs.organization?.organization.tagColor(for: token.value)?.color
    }
}
