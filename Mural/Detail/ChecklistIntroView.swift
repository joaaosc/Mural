import MuralEditorKit
import MuralKit
import StretchTextUI
import SwiftUI

/// Texto de abertura da lista, dobrado pelo StretchText como o corpo das notas.
struct ChecklistIntroView: View {
    let item: BoardItem
    let session: BoardWindowSession?

    @Environment(\.detailTextScale) private var textScale
    /// O ajuste global da dobra; a lista pode ter a escolha dela (`BoardWindowSession.foldOverrides`).
    @Environment(\.foldsNoteParagraphs) private var foldsByDefault

    var body: some View {
        let folds = session?.foldOverrides[item.id] ?? foldsByDefault
        if let result = NoteFolding.fold(for: item, folds: folds) {
            FoldedTextView(itemID: item.id, result: result, session: session, rows: MarkdownRows(result))
                // Como na página da nota: trocar a dobra remonta a view, sem apagar a memória dos parágrafos abertos.
                .id(folds)
                .stretchMarkdownStyle(.checklistIntro(scale: textScale))
                .mathFontMetrics(.checklistIntro(scale: textScale))
        }
    }
}
