import MuralKit
import SwiftUI

/// Post-it ampliado em edição: o texto no próprio papel colorido e as cinco
/// cores embaixo. Post-it não usa Markdown nem dobra.
struct StickyEditorView: View {
    let itemID: UUID
    let session: BoardWindowSession

    @State private var draft: NoteDraft
    @FocusState private var isFocused: Bool
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale

    init(itemID: UUID, session: BoardWindowSession) {
        self.itemID = itemID
        self.session = session
        _draft = State(initialValue: session.noteDraft(for: itemID))
    }

    var body: some View {
        VStack(spacing: 22) {
            TextEditor(text: $draft.text)
                .font(.detail(.title3, design: .rounded, scale: textScale))
                .foregroundStyle(Theme.stickyInk)
                .scrollContentBackground(.hidden)
                .focused($isFocused)
                .padding(.horizontal, 19)
                .padding(.vertical, 24)
                .frame(maxWidth: layout.stickySide, maxHeight: layout.stickySide)
                .aspectRatio(1, contentMode: .fit)
                .background(Theme.sticky(draft.color), in: Theme.shape(for: .sticky))
                .cardShadow()
                .accessibilityLabel("Texto da nota adesiva")
            StickyColorPicker(selection: $draft.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: draft) { _, newDraft in
            session.setNoteDraft(newDraft, for: itemID)
        }
        .onKeyPress(.escape) {
            session.finishEditing()
            return .handled
        }
        .onAppear(perform: focus)
    }

    private func focus() {
        // No `onAppear` a página ainda está entrando e o campo recusa o foco: o pedido vai na volta seguinte.
        Task { @MainActor in isFocused = true }
    }
}
