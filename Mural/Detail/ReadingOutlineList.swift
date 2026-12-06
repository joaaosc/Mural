import SwiftUI

/// A aba "Sumário" do painel de leitura: os títulos do PDF com a página de cada um, e clicar numa linha leva o documento até
/// ela. Sem sumário, a aba mostra as páginas em lista simples e um texto curto dizendo isso.
struct ReadingOutlineList: View {
    let tools: ReadingTools

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !tools.hasDocument {
                    Text("Abrindo o documento…")
                        .foregroundStyle(.secondary)
                        .padding(8)
                } else if tools.outline.isEmpty {
                    Text("Este documento não tem sumário.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                    ForEach(0..<tools.pageCount, id: \.self) { index in
                        ReadingPanelRow(
                            title: String(
                                localized: "Página \(index + 1)", comment: "Linha do sumário de um PDF sem sumário; o valor é o número"),
                            pageNumber: nil,
                            identifier: "reading-outline-row-\(index)"
                        ) {
                            tools.goToPage(index)
                        }
                    }
                } else {
                    ForEach(tools.outline) { entry in
                        ReadingPanelRow(
                            title: entry.title, pageNumber: entry.pageIndex.map { $0 + 1 }, level: entry.level,
                            isEnabled: entry.pageIndex != nil, identifier: "reading-outline-row-\(entry.id)"
                        ) {
                            if let pageIndex = entry.pageIndex { tools.goToPage(pageIndex) }
                        }
                    }
                }
            }
            .padding(8)
        }
        .dissolvesUnderFixedBars()
    }
}
