import SwiftUI

/// A aba "Sumário" do painel de leitura: as páginas do PDF em lista, e clicar numa leva o documento até ela.
struct ReadingOutlineList: View {
    let tools: ReadingTools

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if tools.hasDocument {
                    ForEach(0..<tools.pageCount, id: \.self) { index in
                        ReadingPanelRow(
                            title: "Página \(index + 1)", pageNumber: nil,
                            identifier: "reading-outline-row-\(index)"
                        ) {
                            tools.goToPage(index)
                        }
                    }
                } else {
                    Text("Abrindo o documento…")
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
            }
            .padding(8)
        }
    }
}
