import MuralKit
import SwiftUI

/// Nota em página de leitura (Markdown com parágrafos dobráveis), ou post-it ampliado;
/// no modo de edição, o editor de cada um.
struct TextDetailView: View {
    let item: BoardItem
    let model: BoardModel?
    let session: BoardWindowSession?

    @State private var scrollPosition = ScrollPosition()
    @State private var metrics = DetailScrollMetrics()
    @State private var savedPosition: ReadingPosition?
    @State private var restoring = false
    @State private var presentationToken: ReadingPresentationToken?
    @Environment(\.readingLayout) private var layout
    @Environment(\.detailTextScale) private var textScale
    @State private var scaleAnchor = TextScaleAnchor()

    var body: some View {
        if let session, session.editingItemID == item.id {
            if item.kind == .sticky {
                StickyEditorView(itemID: item.id, session: session)
            } else {
                NoteEditorView(itemID: item.id, session: session)
                    .frame(maxWidth: layout.noteEditorWidth, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 100)
                    .padding(.bottom, 90)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity)
            }
        } else if item.kind == .sticky {
            ScrollView {
                Text(item.displayText)
                    .font(.system(.title2, design: .monospaced))
                    .foregroundStyle(Theme.stickyInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(36)
            }
            .frame(maxWidth: layout.stickySide, maxHeight: layout.stickySide)
            .aspectRatio(1, contentMode: .fit)
            .background(Theme.sticky(item.stickyColor), in: .rect(cornerRadius: 6))
            .cardShadow()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                NotePageContent(item: item, model: model, session: session)
                    .frame(maxWidth: layout.noteWidth, alignment: .leading)
                    // A coluna inteira, medida pelos testes de interface (a largura acompanha a janela).
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("note-page-column")
                    .padding(.top, 110)
                    .padding(.bottom, 110)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity)
            }
            .scrollPosition($scrollPosition)
            .discreetScrollIndicators()
            .onScrollGeometryChange(for: DetailScrollMetrics.self) { geometry in
                DetailScrollMetrics(geometry)
            } action: { oldMetrics, newMetrics in
                metrics = newMetrics
                if let targetY = scaleAnchor.update(
                    scale: textScale, oldVisibleMinY: oldMetrics.visibleRect.minY,
                    oldContentHeight: oldMetrics.contentSize.height, newContentHeight: newMetrics.contentSize.height)
                {
                    scrollPosition.scrollTo(y: targetY)
                    capturePosition(visibleContentY: targetY)
                }
                confirmRestoreIfPossible()
            }
            .onScrollPhaseChange { _, phase in
                guard phase == .idle else { return }
                capturePosition()
            }
            .task(id: item.id) { beginRestore() }
            .allowsHitTesting(!restoring)
            .readingRestoreTimeout(isRestoring: restoring) {
                restoring = false
                if let token = presentationToken { _ = session?.finishReadingRestore(token: token) }
            }
            .accessibilityHidden(restoring)
        }
    }

    private func beginRestore() {
        guard let session else { return }
        let token = session.readingPresentationToken(for: item.id)
        presentationToken = token
        savedPosition = session.beginReadingRestore(token: token)
        guard case .item = savedPosition else {
            restoring = false
            _ = session.finishReadingRestore(token: token)
            return
        }
        restoring = true
        confirmRestoreIfPossible()
    }

    private func confirmRestoreIfPossible() {
        guard restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token), let savedPosition,
            metrics.containerSize != .zero, metrics.contentSize != .zero,
            let targetY = ReadingPosition.itemTargetY(
                savedPosition,
                contentHeight: metrics.contentSize.height,
                viewportHeight: metrics.containerSize.height,
                contentInsetsTop: metrics.contentInsets.top,
                contentInsetsBottom: metrics.contentInsets.bottom)
        else { return }
        if abs(metrics.visibleRect.minY - targetY) > 1 {
            scrollPosition.scrollTo(y: targetY)
            return
        }
        restoring = false
        _ = session.finishReadingRestore(token: token)
    }

    /// Grava a posição de leitura; `visibleContentY` vem da escala nova do texto, antes de a rolagem chegar lá.
    private func capturePosition(visibleContentY: CGFloat? = nil) {
        guard !restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token),
            session.restorationPhase == .ready
        else { return }
        let y = visibleContentY ?? metrics.visibleRect.minY
        let position = ReadingPosition.item(itemID: item.id, visibleContentY: max(0, y))
        session.recordReadingPosition(position, token: token)
    }
}
