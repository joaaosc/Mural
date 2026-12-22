import MuralEditorKit
import MuralKit
import StretchTextUI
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
    /// Zoom da janela, só para publicar o progresso da leitura; `nil` nas prévias.
    @Environment(DetailZoomController.self) private var zoom: DetailZoomController?
    /// O painel de leitura da janela (sumário e busca da nota) e as abas, de onde vem o pedido da busca de conteúdo.
    @Environment(ReadingTools.self) private var reading: ReadingTools?
    @Environment(MuralTabs.self) private var tabs: MuralTabs?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var comfort = ReadingComfortPreference()
    @State private var scaleAnchor = TextScaleAnchor()

    @Environment(\.foldsNoteParagraphs) private var foldsByDefault
    @State private var prepared: PreparedNote?

    var body: some View {
        if let session, session.editingItemID == item.id {
            if item.kind == .sticky {
                StickyEditorView(itemID: item.id, session: session)
            } else {
                NoteEditorView(itemID: item.id, session: session)
                    // A coluna acompanha a letra como na leitura (`noteWidth(scale:)`), com os mesmos 80 pt a mais do Markdown cru.
                    .frame(maxWidth: layout.noteWidth(scale: textScale) + 80, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 100)
                    .padding(.bottom, 90)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity)
            }
        } else if item.kind == .sticky {
            ScrollView {
                Text(item.displayText)
                    .font(.detail(.title3, design: .rounded, scale: textScale))
                    .foregroundStyle(Theme.stickyInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(24)
            }
            .frame(maxWidth: layout.stickySide, maxHeight: layout.stickySide)
            .aspectRatio(1, contentMode: .fit)
            .background(Theme.sticky(item.stickyColor), in: Theme.shape(for: .sticky))
            .cardShadow()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if (item.text?.utf8.count ?? 0) > 32_768 {
            let folds = session?.foldOverrides[item.id] ?? foldsByDefault
            let key = PreparedNote.Key(item, folds: folds)
            Group {
                if let prepared, prepared.key.id == item.id {
                    page(prepared)
                        .disabled(prepared.key != key)
                } else {
                    ProgressView()
                }
            }
            .task(id: key) {
                guard prepared?.key != key else { return }
                if let loaded = try? await PreparedNote.load(item, folds: folds), !Task.isCancelled {
                    prepared = loaded
                }
            }
        } else {
            page(nil)
        }
    }

    private func page(_ document: PreparedNote?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                NotePageContent(item: item, model: model, session: session, prepared: document)
                    .environment(\.readingComfort, comfort.value)
                    .frame(maxWidth: layout.noteWidth(scale: textScale), alignment: .leading)
                    // A coluna inteira, medida pelos testes de interface (a largura acompanha a janela).
                    .uiTestProbe("note-page-column")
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
                publishProgress(newMetrics)
                if let targetY = scaleAnchor.update(
                    scale: textScale, columnWidth: layout.noteWidth(scale: textScale), layoutKey: comfort.value.noteLayoutKey,
                    oldVisibleMinY: oldMetrics.visibleRect.minY, oldContentHeight: oldMetrics.contentSize.height,
                    newContentHeight: newMetrics.contentSize.height)
                {
                    scrollPosition.scrollTo(y: targetY)
                    capturePosition(visibleContentY: targetY, contentHeight: newMetrics.contentSize.height)
                }
                confirmRestoreIfPossible()
            }
            .onScrollPhaseChange { _, phase in
                // A pessoa tomou a rolagem: o título clicado no sumário não segura mais a marca do painel.
                if phase == .interacting || phase == .decelerating { reading?.note.userDidScroll() }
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
            .onDisappear { zoom?.progress.withdraw(owner: item.id) }
            // O sumário e a busca do painel de leitura mandam a página rolar até um título ou um achado.
            .onChange(of: reading?.note.scrollRequest) { _, request in
                if let request { scroll(to: request, with: proxy) }
            }
            // Em que título se lê: os blocos à vista (cada bloco tem o `ReadingBlockAnchor` por id).
            .onScrollTargetVisibilityChange(idType: ReadingBlockAnchor.self, threshold: 0.05) { anchors in
                reading?.note.visibleBlocksChanged(anchors.map(\.block))
            }
            .onScrollTargetVisibilityChange(idType: MarkdownRowID.self, threshold: 0.05) { anchors in
                reading?.note.visibleBlocksChanged(anchors.map(\.block))
            }
            // Resultado da busca de conteúdo que veio do texto desta nota: liga a busca interna no termo.
            .task(id: tabs?.search?.pendingNoteSearch?.id) { await startPendingNoteSearch() }
        }
    }

    /// Rola até o bloco pedido. Espera o próximo desenho: o parágrafo dobrado que a busca acabou de abrir ainda não tem a altura
    /// nova nesta passada.
    private func scroll(to request: NoteScrollRequest, with proxy: ScrollViewProxy) {
        // Título perto do alto (abaixo da barra da janela); achado no meio.
        let anchor = request.reason == .heading ? UnitPoint(x: 0.5, y: 0.14) : UnitPoint.center
        Task { @MainActor in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                if let row = request.row {
                    proxy.scrollTo(row, anchor: anchor)
                } else {
                    proxy.scrollTo(ReadingBlockAnchor(request.block), anchor: anchor)
                }
            }
        }
    }

    /// O pedido da busca de conteúdo espera a posição de leitura gravada voltar: antes disso ela desfaria a rolagem até o achado.
    private func startPendingNoteSearch() async {
        guard let search = tabs?.search, let request = search.pendingNoteSearch, request.itemID == item.id, let reading else { return }
        let deadline = ContinuousClock.now + .seconds(10)
        while restoring, ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
        await reading.startNoteSearch(for: request.term)
        search.consumeNoteSearch(request.id)
    }

    /// A porcentagem lida vai à pílula de zoom. `metrics` já muda a cada quadro; o `ReadingProgress` só grava quando o número
    /// muda e só a pílula o lê, então a rolagem não refaz esta página.
    private func publishProgress(_ metrics: DetailScrollMetrics) {
        guard
            let percent = ReadingProgressValue.scrollPercent(
                offset: metrics.visibleRect.minY, contentHeight: metrics.contentSize.height,
                viewportHeight: metrics.containerSize.height, insetTop: metrics.contentInsets.top,
                insetBottom: metrics.contentInsets.bottom)
        else { return }
        zoom?.progress.publish(.percent(percent), owner: item.id)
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
