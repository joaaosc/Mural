import AppKit
import MuralKit
import PDFKit
import SwiftUI

enum PDFLoadState: Equatable, Sendable {
    case loading
    case loaded
    case failed

    static func result(isValidDocument: Bool) -> Self { isValidDocument ? .loaded : .failed }
}

/// Aceita apenas publicações da carga atual e impede um estado de progresso atrasado de substituir o resultado.
struct PDFLoadStatePublication: Sendable {
    private(set) var requestToken = UUID()
    private(set) var publishedState: PDFLoadState?

    mutating func beginRequest() -> UUID {
        requestToken = UUID()
        publishedState = nil
        return requestToken
    }

    mutating func invalidate() {
        requestToken = UUID()
        publishedState = nil
    }

    func isCurrent(_ token: UUID) -> Bool {
        requestToken == token
    }

    @discardableResult
    mutating func publish(_ state: PDFLoadState, for token: UUID) -> Bool {
        guard isCurrent(token) else { return false }
        guard publishedState == nil || publishedState == .loading else { return false }
        guard !(publishedState == .loading && state == .loading) else { return false }
        publishedState = state
        return true
    }
}

/// Como reabrir a escala de um PDF: no ajuste automático (acompanha a janela) ou numa escala fixa.
enum PDFScaleRestoration: Equatable {
    case autoFit
    case fixed(CGFloat)

    /// `isAutoFit` ausente (posição gravada antes do campo): a escala salva só conta como ajuste se coincide com a do
    /// ajuste atual (±1 %).
    static func resolve(
        savedScale: Double, isAutoFit: Bool?, fitScale: CGFloat, range: ClosedRange<CGFloat>
    ) -> PDFScaleRestoration {
        if ReadingPosition.pdfWasAutoFit(isAutoFit: isAutoFit, savedScale: savedScale, currentFitScale: Double(fitScale)) {
            return .autoFit
        }
        let value = savedScale.isFinite ? CGFloat(savedScale) : fitScale
        return .fixed(min(max(value, range.lowerBound), range.upperBound))
    }
}

/// Ponte para o `PDFView` do PDFKit, que não tem equivalente em SwiftUI.
struct PDFKitView: NSViewRepresentable {
    let itemID: UUID
    let url: URL
    let session: BoardWindowSession?
    /// ⌘= ⌘− ⌘0 e a pílula de zoom chegam ao `PDFView` por aqui.
    var zoom: DetailZoomController?
    /// O painel de leitura (sumário, busca, duas páginas) recebe os comandos do `PDFView` por aqui.
    var reading: ReadingTools?
    /// Duas páginas lado a lado (a preferência `pdfTwoPages`) em vez de uma coluna de páginas.
    var twoPages = false
    /// Os destaques do cartão (`BoardItem.highlights`), a fonte das anotações pintadas.
    var highlights: [PDFHighlight] = []
    let onLoadStateChange: (PDFLoadState) -> Void

    /// Uma coluna de páginas ou duas lado a lado, como um livro aberto (a primeira sozinha, como a capa). Aplicado antes da
    /// instalação e da restauração da posição, para o PDF abrir já no modo certo.
    static func configureDisplay(of view: PDFView, twoPages: Bool) {
        view.displayMode = twoPages ? .twoUpContinuous : .singlePageContinuous
        view.displaysAsBook = twoPages
    }

    func makeNSView(context: Context) -> PDFView {
        let view = HighlightingPDFView()
        view.delegate = context.coordinator
        context.coordinator.highlightList = highlights
        if let zoom {
            zoom.attachPDF(PDFZoomCommands(view: view), owner: context.coordinator)
            context.coordinator.zoom = zoom
        }
        if let reading { context.coordinator.attachReading(reading, to: view) }
        Self.configureDisplay(of: view, twoPages: twoPages)
        context.coordinator.displaysTwoPages = twoPages
        // O padrão do PDFView é manual: sem isto o quadro abriria na largura toda e encolheria quando a restauração ajustasse.
        view.autoScales = true
        view.backgroundColor = .clear
        // Abre o documento fora do Main Actor; a restauração espera ele chegar.
        context.coordinator.loadDocument(at: url, into: view)
        context.coordinator.install(on: view)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        context.coordinator.onLoadStateChange = onLoadStateChange
        if context.coordinator.update(url: url, in: view) {
            context.coordinator.loadDocument(at: url, into: view)
        }
        context.coordinator.setTwoPages(twoPages, in: view)
        context.coordinator.paintHighlights(highlights, in: view)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(itemID: itemID, url: url, session: session, onLoadStateChange: onLoadStateChange)
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.zoom?.detachPDF(owner: coordinator)
        coordinator.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject, PDFViewDelegate {
        let itemID: UUID
        var url: URL
        weak var session: BoardWindowSession?
        weak var pdfView: PDFView?
        weak var zoom: DetailZoomController?
        weak var reading: ReadingTools?
        private var observers: [NSObjectProtocol] = []
        private var pendingCapture: Task<Void, Never>?
        private var savedPosition: ReadingPosition?
        private var presentationToken: ReadingPresentationToken?
        private var isRestoring = true {
            // O botão de duas páginas espera a restauração terminar (ver `setTwoPages`).
            didSet { if isRestoring != oldValue { reading?.setRestoring(isRestoring) } }
        }
        private var restoreApplied = false
        private var expectedPageIndex: Int?
        private var expectedScale: CGFloat?
        private var expectedPoint: CGPoint?
        private var hasFrameObserver = false
        private var lastNotifiedScale: CGFloat?
        private var lastNotifiedFitted: Bool?
        private var didFinalizePresentation = false
        private(set) var restoreCallbackCount = 0
        /// Quantas vezes o destino salvo foi reaplicado nesta apresentação.
        private var restoreAttempts = 0
        /// Prazo para aceitar a posição alcançada; sem ele, cada rolagem do usuário
        /// reaplicaria o destino salvo enquanto a confirmação exata não chegasse.
        private var restoreDeadline: Task<Void, Never>?
        static let maxRestoreAttempts = 4
        static let restoreTimeout: Duration = .milliseconds(1500)
        weak var observedClipView: NSClipView?
        private var documentLoad: Task<Void, Never>?
        /// A busca do painel de leitura em curso, e o aviso adiado dos achados que chegam aos poucos.
        private var search: PDFDocumentSearch?
        private var searchPublish: Task<Void, Never>?
        private var requestedURL: URL?
        private var isLoadingDocument = false
        private var loadStatePublication = PDFLoadStatePublication()
        var onLoadStateChange: (PDFLoadState) -> Void
        /// As anotações de destaque do documento aberto e a lista de que elas saíram (`PDFKitView+Highlights`).
        let painter = PDFHighlightPainter()
        var highlightList: [PDFHighlight] = []
        /// Já há uma leitura da seleção marcada para este quadro: os outros avisos de seleção do mesmo quadro não refazem a conta.
        var isSelectionPublishPending = false

        /// Link dentro do PDF: o arquivo pode ser de um .mural alheio, então só abre endereços seguros.
        /// Implementar este método substitui o padrão do PDFKit, que abriria qualquer esquema.
        func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
            guard ExternalURLPolicy.allowsOpening(url) else { return }
            NSWorkspace.shared.open(url)
        }

        /// Abre o PDF fora do Main Actor (um PDF grande travaria a janela) e o instala
        /// na view quando pronto; pedidos antigos são descartados.
        func loadDocument(at url: URL, into view: PDFView) {
            guard requestedURL != url else { return }
            requestedURL = url
            let requestToken = loadStatePublication.beginRequest()
            documentLoad?.cancel()
            isLoadingDocument = true
            publishLoadState(.loading, for: requestToken)
            // O documento anterior sai já: a posição do item novo não pode ser aplicada nele.
            if view.document != nil { view.document = nil }
            reading?.setDocument(pageCount: 0)
            zoom?.progress.withdraw(owner: itemID)
            documentLoad = Task { [weak self, weak view] in
                let document = await Coordinator.openDocument(at: url)
                guard let self, let view, !Task.isCancelled, self.requestedURL == url,
                    self.loadStatePublication.isCurrent(requestToken)
                else { return }
                self.isLoadingDocument = false
                view.document = document
                self.publishReadingDocument(document)
                self.publishPageProgress(in: view)
                self.paintHighlights(self.highlightList, in: view)
                self.publishLoadState(
                    .result(isValidDocument: document.map { $0.pageCount > 0 } == true),
                    for: requestToken)
                self.restore(in: view)
            }
        }

        /// Deixa o callback retornar antes de alterar estado SwiftUI e descarta publicações de pedidos antigos.
        private func publishLoadState(_ state: PDFLoadState, for requestToken: UUID) {
            Task { @MainActor [weak self] in
                await Task.yield()
                guard let self, self.loadStatePublication.publish(state, for: requestToken) else { return }
                self.onLoadStateChange(state)
            }
        }

        @concurrent
        nonisolated static func openDocument(at url: URL) async -> sending PDFDocument? {
            PDFDocument(url: url)
        }

        init(itemID: UUID, url: URL, session: BoardWindowSession?, onLoadStateChange: @escaping (PDFLoadState) -> Void) {
            self.itemID = itemID
            self.url = url
            self.session = session
            self.onLoadStateChange = onLoadStateChange
            super.init()
        }

        func install(on view: PDFView) {
            pdfView = view
            if let session {
                let token = session.readingPresentationToken(for: itemID)
                presentationToken = token
                savedPosition = session.beginReadingRestore(token: token)
                session.registerReadingFinalizer(for: token) { [weak self] in
                    self?.finalizeBeforeNavigation()
                }
            } else {
                isRestoring = false
            }
            let center = NotificationCenter.default
            for name in [
                Notification.Name.PDFViewPageChanged,
                Notification.Name.PDFViewScaleChanged,
                Notification.Name.PDFViewVisiblePagesChanged,
            ] {
                observers.append(
                    center.addObserver(forName: name, object: view, queue: .main) { [weak self, weak view] _ in
                        Task { @MainActor [weak self, weak view] in
                            guard let self, let view else { return }
                            self.restoreDidChange(in: view)
                        }
                    })
            }
            observers.append(
                center.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self, weak view] _ in
                    Task { @MainActor [weak self, weak view] in
                        guard let self, let view else { return }
                        self.publishPageProgress(in: view)
                    }
                })
            observers.append(
                center.addObserver(forName: .PDFViewSelectionChanged, object: view, queue: .main) { [weak self, weak view] _ in
                    Task { @MainActor [weak self, weak view] in
                        guard let self, let view, !self.isSelectionPublishPending else { return }
                        // Um ⌘A dispara vários avisos seguidos: o primeiro espera os outros chegarem e lê a seleção uma vez só.
                        self.isSelectionPublishPending = true
                        await Task.yield()
                        self.isSelectionPublishPending = false
                        self.publishHighlightSelection(in: view)
                    }
                })
            installLayoutObservers(on: view)
            restore(in: view)
        }

        @discardableResult
        func update(url: URL, in view: PDFView) -> Bool {
            guard self.url != url else { return false }
            publishFinalCapture(in: view)
            pendingCapture?.cancel()
            pendingCapture = nil
            if let presentationToken {
                _ = session?.finishReadingRestore(token: presentationToken)
                session?.unregisterReadingFinalizer(for: presentationToken)
            }
            self.url = url
            didFinalizePresentation = false
            isRestoring = session != nil
            restoreApplied = false
            restoreAttempts = 0
            restoreDeadline?.cancel()
            restoreDeadline = nil
            expectedPageIndex = nil
            expectedScale = nil
            expectedPoint = nil
            if let session {
                let token = session.readingPresentationToken(for: itemID)
                presentationToken = token
                savedPosition = session.beginReadingRestore(token: token)
                session.registerReadingFinalizer(for: token) { [weak self] in
                    self?.finalizeBeforeNavigation()
                }
            } else {
                presentationToken = nil
                savedPosition = nil
            }
            return true
        }

        func restore(in view: PDFView) {
            installLayoutObservers(on: view)
            guard let document = view.document, document.pageCount > 0 else {
                // Ainda abrindo: a restauração continua quando o documento chegar.
                if !isLoadingDocument { finishUnavailableRestore(in: view) }
                return
            }
            guard view.bounds.width > 0, view.bounds.height > 0,
                view.visibleRect.width > 0, view.visibleRect.height > 0
            else { return }
            guard case .pdf(_, let pageIndex, let scale, let point, let isAutoFit) = savedPosition else {
                expectedPageIndex = nil
                expectedScale = nil
                expectedPoint = nil
                view.autoScales = true
                // O ajuste amplia em torno do centro do quadro e deixava o alto da página 1, com a primeira linha, acima dele.
                if let firstPage = document.page(at: 0) {
                    let top = firstPage.bounds(for: .mediaBox)
                    view.go(to: PDFDestination(page: firstPage, at: CGPoint(x: top.minX, y: top.maxY)))
                }
                restoreApplied = true
                confirmRestore(in: view)
                return
            }
            guard let page = document.page(at: min(max(0, pageIndex), document.pageCount - 1)) else {
                finishUnavailableRestore(in: view)
                return
            }
            guard restoreAttempts < Self.maxRestoreAttempts else {
                acceptReachedPosition()
                return
            }
            restoreAttempts += 1
            startRestoreDeadline()
            let bounds = page.bounds(for: .mediaBox)
            let restoration = PDFScaleRestoration.resolve(
                savedScale: Double(scale), isAutoFit: isAutoFit, fitScale: view.scaleFactorForSizeToFit,
                range: Self.scaleRange(minimum: view.minScaleFactor, maximum: view.maxScaleFactor))
            switch restoration {
            case .autoFit:
                // Volta ao ajuste: o PDF acompanha a janela, mesmo que ela tenha mudado de tamanho desde a última vez.
                view.autoScales = true
                expectedScale = nil
            case .fixed(let fixedScale):
                view.autoScales = false
                view.scaleFactor = fixedScale
                expectedScale = fixedScale
            }
            let boundedPoint = CGPoint(
                x: min(max(point.x, bounds.minX), bounds.maxX),
                y: min(max(point.y, bounds.minY), bounds.maxY))
            expectedPageIndex = document.index(for: page)
            expectedPoint = boundedPoint
            view.go(to: PDFDestination(page: page, at: boundedPoint))
            restoreApplied = true
            confirmRestore(in: view)
        }

        func restoreDidChange(in view: PDFView) {
            restoreCallbackCount += 1
            // Trocar entre ajuste e zoom manual pode manter o fator: o quadro do PDF também depende do estado ajustado.
            if lastNotifiedScale != view.scaleFactor || lastNotifiedFitted != view.autoScales {
                lastNotifiedScale = view.scaleFactor
                lastNotifiedFitted = view.autoScales
                zoom?.pdfScaleDidChange()
            }
            guard isRestoring else {
                scheduleCapture(in: view)
                return
            }
            restore(in: view)
            confirmRestore(in: view)
        }

        private func confirmRestore(in view: PDFView) {
            guard isRestoring, restoreApplied, let document = view.document,
                let destination = view.currentDestination,
                let page = destination.page
            else { return }
            // Sem `expectedScale` (ajuste automático), só a página e o ponto contam: a escala é a que a janela der.
            if let expectedPageIndex, let expectedPoint {
                guard document.index(for: page) == expectedPageIndex,
                    expectedScale.map({ abs(view.scaleFactor - $0) <= 0.01 }) ?? true,
                    abs(destination.point.x - expectedPoint.x) <= 1,
                    abs(destination.point.y - expectedPoint.y) <= 1
                else { return }
            }
            acceptReachedPosition()
        }

        /// Libera a leitura onde o PDF estiver: o PDFKit pode ajustar o ponto do destino
        /// alguns pontos (margens, fim do documento) e a confirmação exata nunca chegaria.
        private func acceptReachedPosition() {
            restoreDeadline?.cancel()
            restoreDeadline = nil
            guard isRestoring else { return }
            isRestoring = false
            if let presentationToken {
                _ = session?.finishReadingRestore(token: presentationToken)
            }
        }

        private func startRestoreDeadline() {
            guard restoreDeadline == nil else { return }
            restoreDeadline = Task { [weak self] in
                do { try await Task.sleep(for: Self.restoreTimeout) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.restoreDeadline = nil
                self.acceptReachedPosition()
            }
        }

        private func finishUnavailableRestore(in view: PDFView) {
            restoreDeadline?.cancel()
            restoreDeadline = nil
            guard isRestoring else { return }
            expectedPageIndex = nil
            expectedScale = nil
            expectedPoint = nil
            restoreApplied = false
            view.autoScales = true
            isRestoring = false
            if let presentationToken {
                _ = session?.finishReadingRestore(token: presentationToken)
            }
        }

        private func installLayoutObservers(on view: PDFView) {
            let center = NotificationCenter.default
            if !hasFrameObserver {
                view.postsFrameChangedNotifications = true
                observers.append(
                    center.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) {
                        [weak self, weak view] _ in
                        Task { @MainActor [weak self, weak view] in
                            guard let self, let view else { return }
                            self.restoreDidChange(in: view)
                        }
                    })
                hasFrameObserver = true
            }
            guard observedClipView == nil, let clipView = findClipView(in: view) else { return }
            observedClipView = clipView
            clipView.postsBoundsChangedNotifications = true
            observers.append(
                center.addObserver(forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main) {
                    [weak self, weak view] _ in
                    Task { @MainActor [weak self, weak view] in
                        guard let self, let view else { return }
                        self.restoreDidChange(in: view)
                    }
                })
        }

        private func findClipView(in view: NSView) -> NSClipView? {
            if let clipView = view as? NSClipView { return clipView }
            for child in view.subviews {
                if let result = findClipView(in: child) { return result }
            }
            return nil
        }

        private func scheduleCapture(in view: PDFView) {
            guard let session,
                session.restorationPhase == .ready,
                session.acceptsPersistence(for: session.boardID, generation: session.presentationGeneration),
                view.currentDestination != nil,
                view.document != nil
            else { return }
            guard let token = presentationToken else { return }
            pendingCapture?.cancel()
            pendingCapture = Task { [weak self, weak view] in
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, let view, !Task.isCancelled,
                    let destination = view.currentDestination,
                    let page = destination.page,
                    let document = view.document
                else { return }
                let index = document.index(for: page)
                let bounds = page.bounds(for: .mediaBox)
                let position = ReadingPosition.clampedPDF(
                    itemID: self.itemID,
                    pageIndex: index,
                    pageCount: document.pageCount,
                    scale: Double(view.scaleFactor),
                    scaleRange: Self.scaleRange(minimum: Double(view.minScaleFactor), maximum: Double(view.maxScaleFactor)),
                    pointInPage: BoardPoint(x: destination.point.x, y: destination.point.y),
                    pageBounds: bounds,
                    isAutoFit: view.autoScales)
                self.session?.recordReadingPosition(position, token: token)
            }
        }

        private func publishFinalCapture(in view: PDFView) {
            guard !isRestoring else { return }
            pendingCapture?.cancel()
            pendingCapture = nil
            captureNow(in: view)
        }

        private func captureNow(in view: PDFView) {
            guard let session, let token = presentationToken,
                session.acceptsReadingPresentation(token),
                session.restorationPhase == .ready,
                let destination = view.currentDestination,
                let page = destination.page,
                let document = view.document
            else { return }
            let bounds = page.bounds(for: .mediaBox)
            let position = ReadingPosition.clampedPDF(
                itemID: itemID,
                pageIndex: document.index(for: page),
                pageCount: document.pageCount,
                scale: Double(view.scaleFactor),
                scaleRange: Self.scaleRange(minimum: Double(view.minScaleFactor), maximum: Double(view.maxScaleFactor)),
                pointInPage: BoardPoint(x: destination.point.x, y: destination.point.y),
                pageBounds: bounds,
                isAutoFit: view.autoScales)
            session.recordReadingPosition(position, token: token)
        }

        /// Chamado pela sessão antes de avançar a geração de navegação. O
        /// token ainda é válido neste ponto; a desmontagem posterior não deve
        /// depender da ordem dos callbacks de SwiftUI.
        private func finalizeBeforeNavigation() {
            guard !didFinalizePresentation else { return }
            didFinalizePresentation = true
            if let pdfView {
                publishFinalCapture(in: pdfView)
            }
            if let presentationToken {
                session?.unregisterReadingFinalizer(for: presentationToken)
            }
        }

        static func scaleRange<T: BinaryFloatingPoint>(minimum: T, maximum: T) -> ClosedRange<T> {
            let lower = minimum.isFinite ? minimum : 0
            return lower...(maximum.isFinite ? max(lower, maximum) : lower)
        }

        isolated deinit {
            pendingCapture?.cancel()
            restoreDeadline?.cancel()
            documentLoad?.cancel()
            searchPublish?.cancel()
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        func invalidate() {
            finalizeBeforeNavigation()
            zoom?.progress.withdraw(owner: itemID)
            loadStatePublication.invalidate()
            pendingCapture?.cancel()
            restoreDeadline?.cancel()
            restoreDeadline = nil
            documentLoad?.cancel()
            documentLoad = nil
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            if let presentationToken {
                _ = session?.finishReadingRestore(token: presentationToken)
                session?.unregisterReadingFinalizer(for: presentationToken)
            }
            presentationToken = nil
            cancelSearch(in: pdfView)
            painter.removeAll()
            reading?.highlights.detach(owner: self)
            reading?.detachPDF(owner: self)
        }

        // MARK: Ferramentas de leitura

        /// "página 4 de 690" na pílula de zoom. Depois de `finalizeBeforeNavigation` um aviso atrasado não publica mais: o valor
        /// já foi retirado e a página nova seria sobrescrita por ele.
        private func publishPageProgress(in view: PDFView) {
            guard !didFinalizePresentation, let document = view.document, document.pageCount > 0, let page = view.currentPage
            else { return }
            let index = document.index(for: page)
            guard index != NSNotFound else { return }
            zoom?.progress.publish(.page(index + 1, pages: document.pageCount), owner: itemID)
        }

        /// Entrega ao painel as páginas e o sumário do documento recém-aberto.
        private func publishReadingDocument(_ document: PDFDocument?) {
            guard let document, document.pageCount > 0 else {
                reading?.setDocument(pageCount: 0)
                return
            }
            reading?.setDocument(
                outline: PDFOutlineEntry.flatten(document.outlineRoot, in: document), pageCount: document.pageCount)
        }

        /// Entrega ao painel de leitura os comandos deste `PDFView`.
        func attachReading(_ tools: ReadingTools, to view: PDFView) {
            reading = tools
            tools.attachPDF(readingCommands(for: view), owner: self)
            attachHighlights(tools.highlights, to: view)
            tools.setRestoring(isRestoring)
        }

        /// O modo de exibição em uso: uma coluna de páginas ou duas lado a lado.
        var displaysTwoPages = false

        /// Troca entre uma e duas páginas guardando o destino de agora: o ajuste automático volta a ligar (a escala de uma página
        /// não serve para duas) e o PDF retorna ao destino. Durante a restauração da posição só o modo muda; a restauração, que
        /// reaplica o destino salvo a cada mudança de layout, segue sozinha.
        func setTwoPages(_ twoPages: Bool, in view: PDFView) {
            guard twoPages != displaysTwoPages else { return }
            displaysTwoPages = twoPages
            let destination = isRestoring ? nil : view.currentDestination
            PDFKitView.configureDisplay(of: view, twoPages: twoPages)
            view.autoScales = true
            // Voltar ao ajuste pode manter o fator de escala, e então o PDFView não avisa.
            zoom?.pdfScaleDidChange()
            if let destination { view.go(to: destination) }
        }

        /// Comandos que agem no `PDFView` sem segurá-lo: a view some com a página.
        func readingCommands(for view: PDFView) -> PDFReadingCommands {
            PDFReadingCommands(
                goToPage: { [weak view] index in
                    guard let view, let page = view.document?.page(at: index) else { return }
                    view.go(to: page)
                },
                search: { [weak self, weak view] text in
                    guard let self, let view else { return }
                    self.startSearch(text, in: view)
                },
                cancelSearch: { [weak self, weak view] in self?.cancelSearch(in: view) },
                showResult: { [weak self, weak view] index in
                    guard let self, let view else { return }
                    self.showSearchResult(index, in: view)
                })
        }

        // MARK: Busca no documento

        /// Começa a busca pelo texto, cancelando a anterior.
        func startSearch(_ text: String, in view: PDFView) {
            cancelSearch(in: view)
            guard let document = view.document else { return }
            let run = PDFDocumentSearch(document: document, query: text)
            run.onChange = { [weak self, weak view] in
                guard let self, let view else { return }
                self.scheduleSearchPublish(in: view)
            }
            search = run
            run.start()
        }

        /// Cancela a busca e tira o realce e a seleção que ela deixou no documento.
        func cancelSearch(in view: PDFView?) {
            searchPublish?.cancel()
            searchPublish = nil
            guard let run = search else { return }
            run.cancel()
            search = nil
            view?.highlightedSelections = nil
            if !run.selections.isEmpty { view?.clearSelection() }
        }

        /// O PDFKit entrega os achados um a um; a lista do painel e o realce são refeitos no máximo a cada 60 ms, e na hora ao fim.
        private func scheduleSearchPublish(in view: PDFView) {
            guard let run = search else { return }
            if run.isFinished {
                searchPublish?.cancel()
                searchPublish = nil
                publishSearch(in: view)
                return
            }
            guard searchPublish == nil else { return }
            searchPublish = Task { [weak self, weak view] in
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                guard let self, let view, !Task.isCancelled else { return }
                self.searchPublish = nil
                self.publishSearch(in: view)
            }
        }

        private func publishSearch(in view: PDFView) {
            guard let run = search else { return }
            view.highlightedSelections = run.selections.isEmpty ? nil : run.selections
            reading?.searchDidUpdate(hits: run.hits, isFinished: run.isFinished, isCapped: run.isCapped)
        }

        /// Seleciona o achado no PDF e leva a rolagem até ele.
        func showSearchResult(_ index: Int, in view: PDFView) {
            guard let run = search, run.selections.indices.contains(index) else { return }
            let selection = run.selections[index]
            view.setCurrentSelection(selection, animate: true)
            view.go(to: selection)
        }
    }
}

extension PDFZoomCommands {
    /// Comandos que agem no `PDFView` sem segurá-lo: a view some com a página. Ampliar ou reduzir desliga o ajuste automático,
    /// senão o próximo redimensionamento da janela desfaria o zoom; a mudança de escala já grava a posição de leitura.
    init(view: PDFView) {
        self.init(
            zoomIn: { [weak view] in
                view?.autoScales = false
                view?.zoomIn(nil)
            },
            zoomOut: { [weak view] in
                view?.autoScales = false
                view?.zoomOut(nil)
            },
            fit: { [weak view] in view?.autoScales = true },
            actualSize: { [weak view] in
                view?.autoScales = false
                view?.scaleFactor = 1
            },
            canZoomIn: { [weak view] in view?.canZoomIn ?? false },
            canZoomOut: { [weak view] in view?.canZoomOut ?? false },
            isFitted: { [weak view] in view?.autoScales ?? true })
    }
}
