import MuralKit
import SwiftUI

/// Lista "Things I need": título grande, texto de abertura e seções com itens marcáveis.
struct ChecklistDetailView: View {
    let item: BoardItem
    let model: BoardModel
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
        let document = item.checklistDocument
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(document.title)
                        .detailFont(.largeTitle, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                    ChecklistIntroView(item: item, session: session)
                    let progress = document.progress
                    Text("\(progress.done) de \(progress.total) marcados")
                        .detailFont(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(document.sections) { section in
                    VStack(alignment: .leading, spacing: 7) {
                        if !section.title.isEmpty {
                            Text(section.title)
                                .detailFont(.headline)
                                .padding(.bottom, 2)
                        }
                        ForEach(section.entries) { entry in
                            ChecklistRow(entry: entry) {
                                model.toggleChecklistEntry(entry.id, in: item.id)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: layout.formWidth(scale: textScale), alignment: .leading)
            .padding(.top, 100)
            .padding(.bottom, 110)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .discreetScrollIndicators()
        .onScrollGeometryChange(for: DetailScrollMetrics.self) { geometry in
            DetailScrollMetrics(geometry)
        } action: { oldMetrics, newMetrics in
            metrics = newMetrics
            if let targetY = scaleAnchor.update(
                scale: textScale, columnWidth: layout.formWidth(scale: textScale), oldVisibleMinY: oldMetrics.visibleRect.minY,
                oldContentHeight: oldMetrics.contentSize.height, newContentHeight: newMetrics.contentSize.height)
            {
                scrollPosition.scrollTo(y: targetY)
                capturePosition(visibleContentY: targetY, contentHeight: newMetrics.contentSize.height)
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
        .scrollPosition($scrollPosition)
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

    /// Grava a posição de leitura com a fração do texto; `visibleContentY` e `contentHeight` vêm da escala ou da largura
    /// novas, antes de a rolagem chegar lá.
    private func capturePosition(visibleContentY: CGFloat? = nil, contentHeight: CGFloat? = nil) {
        guard !restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token),
            session.restorationPhase == .ready
        else { return }
        let y = visibleContentY ?? metrics.visibleRect.minY
        let position = ReadingPosition.itemSnapshot(
            itemID: item.id, visibleContentY: y, contentHeight: contentHeight ?? metrics.contentSize.height)
        session.recordReadingPosition(position, token: token)
    }
}
