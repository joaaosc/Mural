import MuralKit
import SwiftUI

/// O campo único de busca no alto da barra lateral, com as fichas ativas logo abaixo. Esc limpa texto e fichas e devolve a lista.
struct SearchFieldView: View {
    let search: LibrarySearchModel
    var isFocused: FocusState<Bool>.Binding
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(SidebarMode.murals.searchPrompt, text: Bindable(search).query)
                    .textFieldStyle(.plain)
                    .focused(isFocused)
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
            // Esc sai da busca de uma vez: limpa tudo e solta o foco, e a barra volta à lista de murais.
            .onExitCommand {
                search.clear()
                isFocused.wrappedValue = false
            }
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
    }

    private func tagColor(of token: SearchToken) -> Color? {
        guard token.kind == .tag else { return nil }
        return tabs.organization?.organization.tagColor(for: token.value)?.color
    }
}
