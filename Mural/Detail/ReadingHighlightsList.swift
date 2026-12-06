import SwiftUI

/// A aba "Destaques" do painel de leitura: os trechos marcados no PDF, na ordem das páginas, e no fim os que não foram achados
/// no documento. Clicar numa linha leva o PDF até o trecho; o menu de contexto e a tecla Apagar o removem.
struct ReadingHighlightsList: View {
    let highlights: ReadingHighlights
    let hasDocument: Bool

    /// A lista fica com o teclado depois de um clique numa linha, para a tecla Apagar chegar até ela.
    @FocusState private var isFocused: Bool

    var body: some View {
        let located = highlights.entries.filter(\.isLocated)
        let missing = highlights.entries.filter { !$0.isLocated }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !hasDocument {
                    Text("Abrindo o documento…")
                        .foregroundStyle(.secondary)
                        .padding(8)
                } else if highlights.entries.isEmpty {
                    Text(
                        """
                        Nenhum destaque ainda. Selecione um trecho do PDF e escolha Formatar › Destacar (⌃⌘H), ou clique nele com \
                        o botão direito.
                        """
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .accessibilityIdentifier("reading-highlights-empty")
                } else {
                    ForEach(Array(located.enumerated()), id: \.element.id) { index, entry in
                        row(entry, number: index)
                    }
                    if !missing.isEmpty {
                        Text(Self.missingNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                            .accessibilityIdentifier("reading-highlights-missing")
                        ForEach(Array(missing.enumerated()), id: \.element.id) { index, entry in
                            row(entry, number: located.count + index)
                        }
                    }
                }
            }
            .padding(8)
        }
        .dissolvesUnderFixedBars()
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onDeleteCommand { highlights.removeSelectedEntry() }
        .accessibilityIdentifier("reading-highlights-list")
    }

    private static let missingNote = String(
        localized:
            "Não localizados. O texto destas páginas mudou desde a marcação: os trechos não foram achados e não aparecem no documento.",
        comment: "Aviso sobre destaques do PDF que não foram achados no texto")

    /// `reading-highlight-row-<n>`, contado na ordem em que as linhas aparecem.
    private func row(_ entry: ReadingHighlightEntry, number: Int) -> some View {
        ReadingHighlightRow(
            entry: entry, isSelected: highlights.selectedEntry == entry.id, identifier: "reading-highlight-row-\(number)",
            highlights: highlights
        ) {
            highlights.select(entry.id)
            isFocused = true
        }
    }
}
