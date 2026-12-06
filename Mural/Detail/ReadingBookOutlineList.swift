import SwiftUI

/// A aba "Sumário" do painel de leitura quando a página é um livro: os títulos do sumário do EPUB, com níveis que se recolhem, a
/// linha do capítulo em que se lê marcada, e clicar numa linha leva o livro ao capítulo (e à âncora dele, quando há). Sem sumário,
/// a aba lista os capítulos e diz isso.
struct ReadingBookOutlineList: View {
    let tools: ReadingTools

    /// As linhas recolhidas (por id). Começa tudo aberto; o caminho até a linha atual é aberto sozinho quando o capítulo muda.
    @State private var collapsed: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var currentID: Int? { BookOutlineEntry.currentID(in: tools.bookOutline, chapter: tools.bookChapter) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    content
                }
                .padding(8)
            }
            .dissolvesUnderFixedBars()
            // Ao abrir e a cada capítulo novo: abre os níveis que escondem a linha atual e a deixa à vista.
            .onChange(of: currentID, initial: true) { _, id in reveal(id, with: proxy) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !tools.hasDocument {
            Text("Abrindo o livro…")
                .foregroundStyle(.secondary)
                .padding(8)
        } else if tools.bookOutline.isEmpty {
            Text("Este livro não tem sumário.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            ForEach(0..<tools.bookChapterCount, id: \.self) { index in
                ReadingPanelRow(
                    title: String(
                        localized: "Capítulo \(index + 1)", comment: "Linha do sumário de um livro sem sumário; o valor é o número"),
                    pageNumber: nil, isSelected: index == tools.bookChapter,
                    identifier: "reading-outline-row-\(index)"
                ) {
                    tools.goToChapter(index)
                }
                .id(index)
            }
        } else {
            ForEach(BookOutlineEntry.visible(tools.bookOutline, collapsed: collapsed)) { entry in
                row(entry)
                    .id(entry.id)
            }
        }
    }

    private func row(_ entry: BookOutlineEntry) -> some View {
        HStack(spacing: 0) {
            disclosure(entry)
            ReadingPanelRow(
                title: entry.title, pageNumber: nil, isSelected: entry.id == currentID, isEnabled: entry.chapterIndex != nil,
                identifier: "reading-outline-row-\(entry.id)"
            ) {
                if let chapter = entry.chapterIndex { tools.goToChapter(chapter, fragment: entry.fragment) }
            }
        }
        .padding(.leading, CGFloat(min(entry.level, 7)) * 12)
    }

    /// A setinha de recolher; linha sem filhos guarda o mesmo vão, para os títulos do mesmo nível ficarem alinhados.
    @ViewBuilder
    private func disclosure(_ entry: BookOutlineEntry) -> some View {
        if entry.hasChildren {
            let isCollapsed = collapsed.contains(entry.id)
            Button {
                if isCollapsed { collapsed.remove(entry.id) } else { collapsed.insert(entry.id) }
            } label: {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // O estado vai no RÓTULO: o título diz o que o clique faz agora.
            .accessibilityLabel(isCollapsed ? "Expandir \(entry.title)" : "Recolher \(entry.title)")
            .accessibilityIdentifier("reading-outline-toggle-\(entry.id)")
        } else {
            Color.clear
                .frame(width: 20, height: 28)
                .accessibilityHidden(true)
        }
    }

    private func reveal(_ id: Int?, with proxy: ScrollViewProxy) {
        guard let id else { return }
        let hidden = Set(BookOutlineEntry.ancestorIDs(of: id, in: tools.bookOutline)).intersection(collapsed)
        collapsed.subtract(hidden)
        // Depois do próximo desenho: a linha de um nível que acabou de abrir ainda não existe nesta passada.
        Task { @MainActor in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
        }
    }
}
