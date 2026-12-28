import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// A altura inicial já leva em conta os parágrafos recolhidos, antes de restaurar a rolagem.
struct FoldedTextView: View {
    let itemID: UUID
    let result: FoldResult
    let session: BoardWindowSession?
    let note: NoteReading?
    let rows: MarkdownRows?

    @State private var folds: ParagraphFolds

    init(itemID: UUID, result: FoldResult, session: BoardWindowSession?, note: NoteReading? = nil, rows: MarkdownRows? = nil) {
        self.rows = rows
        self.itemID = itemID
        self.result = result
        self.session = session
        self.note = note
        let closed = session?.workspace.openStretches[itemID]?.collapsed(in: result) ?? []
        _folds = State(initialValue: ParagraphFolds(closed: closed))
    }

    var body: some View {
        let hidden = folds.hidden
        let marks = note?.highlights(isOpen: { !hidden.contains($0) }) ?? []
        Group {
            if let rows {
                MarkdownRowsView(
                    result: result, layout: rows, closed: hidden, highlights: marks,
                    toggleTask: session.map { session in
                        { session.toggleNoteTask(itemID, segment: $0, source: result.segmentation.source) }
                    }
                ) { id, row in
                    ParagraphButton(id: id, row: row) {
                        folds.toggle(id)
                        let memory =
                            folds.closed.isEmpty
                            ? nil
                            : OpenStretchMemory(
                                source: result.segmentation.source,
                                closedIDs: folds.closed,
                                allIDs: result.document.stretchIDs)
                        session?.recordStretches(memory, for: itemID)
                    }
                }
            } else {
                StretchMarkdownView(result: result, state: .constant(StretchState(document: result.document)))
                    .stretchMarkdownHighlights(marks)
            }
        }
        .scrollTargetLayout(isEnabled: note != nil)
        .onChange(of: result) { _, new in
            if let existing = session?.workspace.openStretches[itemID],
                let pruned = existing.pruned(for: new),
                pruned != existing
            {
                session?.recordStretches(pruned, for: itemID)
            }
            folds = ParagraphFolds(closed: session?.workspace.openStretches[itemID]?.collapsed(in: new) ?? [])
            folds.search(note?.stretchesToOpen ?? [])
        }
        .onChange(of: note?.stretchesToOpen, initial: true) { _, ids in
            folds.search(ids ?? [])
        }
        .onChange(of: note?.scrollRequest) { _, request in
            guard let request, request.reason == .match, let id = note?.index?.stretch(ofBlock: request.block) else { return }
            folds.reveal(id)
        }
    }
}
