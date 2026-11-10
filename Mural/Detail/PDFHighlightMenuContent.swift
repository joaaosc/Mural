import SwiftUI

/// Os itens de destaque do menu Formatar, para o PDF aberto: destacar a seleção (⌃⌘H, na última cor), escolher a cor e remover
/// o destaque que a seleção toca. Sem PDF aberto, apagados.
struct PDFHighlightMenuContent: View {
    let highlights: ReadingHighlights?

    var body: some View {
        Section {
            Button("Destacar") { highlights?.apply() }
                .keyboardShortcut("h", modifiers: [.command, .control])
                .disabled(!(highlights?.canApply ?? false))
            Menu("Cor do Destaque") {
                ForEach(PDFHighlightGeometry.choices, id: \.self) { color in
                    Button(color.displayName) { highlights?.apply(color) }
                }
            }
            .disabled(!(highlights?.canApply ?? false))
            Button((highlights?.selectionTargets.count ?? 0) > 1 ? "Remover Destaques" : "Remover Destaque") {
                highlights?.removeSelectionTargets()
            }
            .disabled(!(highlights?.canRemove ?? false))
        }
    }
}
