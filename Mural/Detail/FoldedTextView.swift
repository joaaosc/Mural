import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// Texto dobrado pelo StretchText numa tela de leitura. Os parágrafos abrem e
/// fecham no lugar, e os abertos ficam guardados na sessão para a próxima vez.
///
/// Os parágrafos guardados são abertos já no estado inicial, antes do primeiro
/// layout, para que a restauração da rolagem encontre a altura certa.
///
/// Na página de uma nota (`note` presente), a busca do painel de leitura pinta os achados no texto e abre os parágrafos dobrados
/// que os guardam, só enquanto a busca vale: o que a busca abriu fecha quando ela acaba e nunca vai para a memória da sessão.
struct FoldedTextView: View {
    let itemID: UUID
    let result: FoldResult
    let session: BoardWindowSession?
    let note: NoteReading?
    let rows: MarkdownRows?

    @State private var state: StretchState
    /// Os trechos que a BUSCA abriu (e a pessoa não): os únicos que ela fecha de volta e que não entram na memória da sessão.
    @State private var searchOpened = SearchOpenedStretches()

    init(itemID: UUID, result: FoldResult, session: BoardWindowSession?, note: NoteReading? = nil, rows: MarkdownRows? = nil) {
        self.rows = rows
        self.itemID = itemID
        self.result = result
        self.session = session
        self.note = note
        _state = State(initialValue: Self.restoredState(itemID: itemID, result: result, session: session))
    }

    @ViewBuilder
    private var markdown: some View {
        let marks = note?.highlights(isOpen: { state.isOpen($0) }) ?? []
        if let rows {
            LazyMarkdownView(
                result: result, layout: rows, state: $state, highlights: marks,
                toggleTask: session.map { session in
                    { session.toggleNoteTask(itemID, segment: $0, source: result.segmentation.source) }
                })
        } else {
            StretchMarkdownView(result: result, state: $state)
                .stretchMarkdownHighlights(marks)
        }
    }

    var body: some View {
        markdown
            .scrollTargetLayout(isEnabled: note != nil)
            .onChange(of: result) { old, new in
                adopt(new, replacing: old)
            }
            .onChange(of: state.openIDs) { _, ids in
                record(ids)
            }
            .onChange(of: note?.stretchesToOpen, initial: true) { _, ids in
                searchOpened.sync(&state, with: ids ?? [])
            }
    }

    /// Frases curtas novas para o mesmo texto mantêm os abertos. Texto novo reabre só o que a sessão
    /// guarda para ele (como depois de marcar uma tarefa); numa edição comum a memória é do texto velho
    /// e tudo volta dobrado.
    private func adopt(_ new: FoldResult, replacing old: FoldResult) {
        if new.segmentation.source == old.segmentation.source {
            state.replaceDocument(new.document)
        } else {
            searchOpened.reset()
            state = Self.restoredState(itemID: itemID, result: new, session: session)
            searchOpened.sync(&state, with: note?.stretchesToOpen ?? [])
        }
    }

    private func record(_ ids: Set<StretchID>) {
        session?.recordOpenStretches(ids.subtracting(searchOpened.ids), for: itemID, source: result.segmentation.source)
    }

    private static func restoredState(itemID: UUID, result: FoldResult, session: BoardWindowSession?) -> StretchState {
        var state = StretchState(document: result.document)
        for id in session?.openStretchIDs(for: itemID, source: result.segmentation.source) ?? [] {
            state.toggle(id)
        }
        return state
    }
}
