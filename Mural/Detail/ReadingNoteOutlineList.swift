import MuralKit
import SwiftUI

/// A aba "Sumário" do painel de leitura quando a página é uma nota: os títulos do Markdown, com níveis que se recolhem, a linha do
/// título em que se lê marcada, e clicar numa linha rola a página até o título. Nota sem títulos diz isso.
struct ReadingNoteOutlineList: View {
    let tools: ReadingTools

    /// As linhas recolhidas (por id). Começa tudo aberto; o caminho até a linha atual é aberto sozinho quando o título atual muda.
    @State private var collapsed: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var note: NoteReading { tools.note }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    content
                }
                .padding(8)
            }
            .dissolvesUnderFixedBars()
            // Ao abrir e a cada título novo: abre os níveis que escondem a linha atual e a deixa à vista.
            .onChange(of: note.currentHeadingID, initial: true) { _, id in reveal(id, with: proxy) }
            // Outro sumário (nota nova, texto mudou): as marcas de recolhido eram do anterior.
            .onChange(of: note.headings.count) { collapsed = [] }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let index = note.index, !index.headings.isEmpty {
            ForEach(index.visibleHeadings(collapsed: collapsed)) { heading in
                row(heading)
                    .id(heading.id)
            }
        } else {
            Text("Esta nota não tem títulos.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(8)
                .accessibilityIdentifier("reading-outline-empty")
        }
    }

    private func row(_ heading: NoteReadingIndex.Heading) -> some View {
        HStack(spacing: 0) {
            disclosure(heading)
            ReadingPanelRow(
                title: heading.title, pageNumber: nil, isSelected: heading.id == note.currentHeadingID,
                identifier: "reading-outline-row-\(heading.id)"
            ) {
                tools.goToNoteHeading(heading.id)
            }
        }
        .padding(.leading, CGFloat(min(heading.level, 7)) * 12)
    }

    /// A setinha de recolher; linha sem filhos guarda o mesmo vão, para os títulos do mesmo nível ficarem alinhados.
    @ViewBuilder
    private func disclosure(_ heading: NoteReadingIndex.Heading) -> some View {
        if heading.hasChildren {
            let isCollapsed = collapsed.contains(heading.id)
            Button {
                if isCollapsed { collapsed.remove(heading.id) } else { collapsed.insert(heading.id) }
            } label: {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // O estado vai no RÓTULO: o título diz o que o clique faz agora.
            .accessibilityLabel(isCollapsed ? "Expandir \(heading.title)" : "Recolher \(heading.title)")
            .accessibilityIdentifier("reading-outline-toggle-\(heading.id)")
        } else {
            Color.clear
                .frame(width: 20, height: 28)
                .accessibilityHidden(true)
        }
    }

    private func reveal(_ id: Int?, with proxy: ScrollViewProxy) {
        guard let id, let index = note.index else { return }
        let hidden = Set(index.ancestorIDs(of: id)).intersection(collapsed)
        collapsed.subtract(hidden)
        // Depois do próximo desenho: a linha de um nível que acabou de abrir ainda não existe nesta passada.
        Task { @MainActor in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
        }
    }
}
