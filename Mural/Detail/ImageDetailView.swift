import MuralKit
import SwiftUI
import VisionKit

/// Imagem centralizada com a paleta à esquerda, metadados à direita e legenda editável embaixo.
struct ImageDetailView: View {
    let item: BoardItem
    let model: BoardModel
    let session: BoardWindowSession?

    @State private var analysis = ImageDetailAnalysis()
    @State private var caption = ""
    @State private var scrollPosition = ScrollPosition()
    @State private var metrics = DetailScrollMetrics()
    @State private var savedPosition: ReadingPosition?
    @State private var restoring = false
    @State private var presentationToken: ReadingPresentationToken?
    @Environment(\.readingLayout) private var layout
    /// Zoom da janela; `nil` nas prévias, que mostram a foto ajustada.
    @Environment(DetailZoomController.self) private var zoom: DetailZoomController?

    private var ratio: CGFloat { BoardLayout.aspectRatio(for: item) }

    private var rows: [(label: String, value: String)] {
        let date = item.createdAt.formatted(.dateTime.day().month(.twoDigits).year())
        let dateLabel = String(localized: "Data", comment: "Rótulo da data da foto, na coluna de informações")
        guard let meta = item.imageMetadata else { return [(dateLabel, date)] }
        var rows = [
            (String(localized: "Resolução", comment: "Rótulo da resolução da foto, na coluna de informações"), meta.resolutionText),
            (String(localized: "Tamanho", comment: "Rótulo do tamanho do arquivo da foto, na coluna de informações"), meta.fileSizeText),
            (dateLabel, date),
        ]
        if let profile = meta.colorProfile {
            rows.append((String(localized: "Perfil de cor", comment: "Rótulo do perfil de cor da foto, na coluna de informações"), profile))
        }
        return rows
    }

    /// A foto no tamanho que a página oferece (`ReadingLayout`). Antes da primeira medida, o ajuste de antes: 62 % da altura.
    @ViewBuilder
    private var photo: some View {
        let thumbnail = ThumbnailView(
            url: model.fileURL(for: item), kind: .image, maxPixelSize: 2400, contentMode: .fit, showsRetry: true)
        let fitted = layout.imageSize(aspectRatio: ratio)
        if let zoom, fitted.width > 0, fitted.height > 0 {
            ImageZoomView(
                url: model.fileURL(for: item), title: CardAccessibilityValue.name(for: item), fitSize: fitted,
                pixelSize: pixelSize(fallback: fitted), zoom: zoom, analysis: analysis, canCreate: canCreate)
        } else if fitted.width > 0, fitted.height > 0 {
            thumbnail.frame(width: fitted.width, height: fitted.height)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(CardAccessibilityValue.name(for: item))
        } else {
            thumbnail
                .aspectRatio(ratio, contentMode: .fit)
                .containerRelativeFrame(.vertical) { height, _ in height * 0.62 }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(CardAccessibilityValue.name(for: item))
        }
    }

    /// Pixels da foto, para o tamanho real; sem metadados, o próprio ajuste vale como 100 %.
    private func pixelSize(fallback: CGSize) -> CGSize {
        guard let meta = item.imageMetadata, meta.pixelWidth > 0, meta.pixelHeight > 0 else { return fallback }
        return CGSize(width: meta.pixelWidth, height: meta.pixelHeight)
    }

    private var canCreate: Bool { session?.canEdit == true && session?.undoManager != nil }

    @ViewBuilder
    private var analysisControls: some View {
        if let session, let zoom, session.model === model,
            !session.isPresentationSuspended, !session.isClosed, session.path.last == .item(item.id),
            let url = model.fileURL(for: item), ImageDetailAnalysis.isSupported,
            layout.imageSize(aspectRatio: ratio).width > 0, layout.imageSize(aspectRatio: ratio).height > 0
        {
            VStack(spacing: 10) {
                if analysis.isActive {
                    ViewThatFits(in: .horizontal) {
                        HStack { activeActions }
                        VStack { activeActions }
                    }
                    if !analysis.choices.isEmpty {
                        Menu("Escolher recorte") {
                            ForEach(Array(analysis.choices.enumerated()), id: \.element) { index, subject in
                                Button("Recorte \(index + 1)") { analysis.createCard(subject: subject) }
                            }
                        }
                    }
                } else {
                    Button("Selecionar texto e recortes", systemImage: "text.viewfinder") {
                        zoom.imageAnalysis = analysis
                        analysis.activate(url: url, session: session, item: item, token: session.readingPresentationToken(for: item.id))
                    }
                }
                if let message = analysis.message {
                    Text(message).font(.callout).multilineTextAlignment(.center)
                }
            }
        }
    }

    @ViewBuilder
    private var activeActions: some View {
        if let result = analysis.result {
            if !result.transcript.isEmpty {
                Button("Copiar texto reconhecido", systemImage: "doc.on.doc", action: analysis.copyTranscript)
            }
            if canCreate {
                Button("Colar recorte como novo cartão", systemImage: "plus.rectangle") { analysis.createCard() }
                    .disabled(analysis.isCreating)
            }
        } else {
            ProgressView("Analisando imagem…").controlSize(.small)
        }
        Button("Concluir", action: analysis.stop)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if item.titleSetByUser {
                    Text(item.title)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack(alignment: .top, spacing: ReadingLayout.imageColumnSpacing) {
                    PaletteColumn(colors: item.imageMetadata?.palette ?? [])
                        .frame(width: ReadingLayout.paletteWidth)
                        // Sem título em cima, a primeira bolinha ficava na altura do botão Voltar e encostava nele em foto larga.
                        .padding(.top, item.titleSetByUser ? 0 : 24)
                    photo
                        .clipShape(Theme.shape(for: .image))
                    // Em página estreita a foto ganha o lugar dos metadados (`ReadingLayout.showsMetadataColumn`).
                    if layout.showsMetadataColumn {
                        MetadataColumn(rows: rows)
                            .frame(width: ReadingLayout.metadataWidth, alignment: .leading)
                    }
                }
                analysisControls
                TextField("Adicionar legenda…", text: $caption, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.reading)
                    .lineLimit(1...8)
                    .frame(maxWidth: 440)
                    .task(id: caption) {
                        // Grava meio segundo depois da última tecla, não a cada tecla.
                        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                        guard !Task.isCancelled else { return }
                        saveCaptionIfChanged()
                    }
            }
            .padding(.top, 80)
            .padding(.bottom, 110)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: DetailScrollMetrics.self) { geometry in
            DetailScrollMetrics(geometry)
        } action: { _, newMetrics in
            metrics = newMetrics
            confirmRestoreIfPossible()
        }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle else { return }
            capturePosition()
        }
        .discreetScrollIndicators()
        .task(id: item.id) {
            beginRestore()
            caption = session?.captionDraft(for: item.id) ?? item.caption ?? ""
        }
        .onChange(of: caption) { _, text in
            session?.setCaptionDraft(text, for: item.id)
        }
        .onChange(of: session?.readingPresentationToken(for: item.id)) { analysis.stop() }
        .onChange(of: session?.isPresentationSuspended) { analysis.stop() }
        .onChange(of: session?.isClosed) { analysis.stop() }
        .onChange(of: item.fileName) { analysis.stop() }
        .onChange(of: item.parentID) { analysis.stop() }
        // Sair da tela cancela a espera acima: grava aqui o que ainda não foi gravado.
        .onDisappear {
            analysis.stop()
            session?.setCaptionDraft(caption, for: item.id)
            session?.commitCaptionDrafts()
            saveCaptionIfChanged()
        }
        .allowsHitTesting(!restoring)
        .readingRestoreTimeout(isRestoring: restoring) {
            restoring = false
            if let token = presentationToken { _ = session?.finishReadingRestore(token: token) }
        }
        .accessibilityHidden(restoring)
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

    private func capturePosition() {
        guard !restoring, let session, let token = presentationToken,
            session.acceptsReadingPresentation(token),
            session.restorationPhase == .ready
        else { return }
        session.recordReadingPosition(
            .item(itemID: item.id, visibleContentY: max(0, metrics.visibleRect.minY)), token: token)
    }

    private func saveCaptionIfChanged() {
        guard caption != (model.item(id: item.id)?.caption ?? "") else { return }
        if let session {
            session.setCaption(caption, for: item.id)
        } else {
            model.setCaption(caption, for: item.id)
        }
    }
}
