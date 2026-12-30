import AppKit
import MuralKit
import Observation
import VisionKit

/// Uma operação por detalhe. O VisionKit pode concluir mesmo depois do cancelamento.
@Observable
final class ImageDetailAnalysis {
    typealias Subject = ImageAnalysisOverlayView.Subject
    enum CreationOutcome: Equatable {
        case created
        /// Outra importação já está ativa; a sessão exibiu o aviso próprio.
        case busy
        case failed
    }

    private static let analyzer = ImageAnalyzer()
    private(set) var result: ImageAnalysis?
    private(set) var imageSize: CGSize = .zero
    private(set) var isActive = false
    private(set) var isCreating = false
    private(set) var message: String?
    private(set) var choices: [Subject] = []
    @ObservationIgnored weak var overlay: ImageAnalysisOverlayView?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var isCurrent: () -> Bool = { false }
    @ObservationIgnored var create: ((CGImage) async throws -> CreationOutcome)?

    isolated deinit { operation?.cancel() }

    static var isSupported: Bool { ImageAnalyzer.isSupported }

    func activate(url: URL, session: BoardWindowSession, item: BoardItem, token: ReadingPresentationToken) {
        guard let model = session.model else { return }
        start(
            url: url, supported: Self.isSupported,
            isCurrent: { [weak session, weak model] in
                guard let session, let model, session.model === model, !session.isClosed, !session.isPresentationSuspended,
                    session.acceptsReadingPresentation(token), session.path.last == .item(item.id),
                    let current = model.item(id: item.id), current.kind == .image
                else { return false }
                return current.fileName == item.fileName && current.parentID == item.parentID
            })
        create = { [weak session] image in
            guard let session else { return .failed }
            if session.refusesImportWhileBusy() { return .busy }
            return try await session.createImageSubject(
                image, source: item, presentation: token, undoManager: session.undoManager) ? .created : .failed
        }
    }

    @discardableResult
    func start(
        url: URL, supported: Bool, isCurrent: @escaping () -> Bool,
        cache: ThumbnailCache = .shared,
        analyze: @escaping @MainActor (CGImage) async throws -> ImageAnalysis = { image in
            try await analyzer.analyze(image, orientation: .up, configuration: .init([.text]))
        }
    ) -> Task<Void, Never>? {
        stop()
        guard supported, isCurrent() else { return nil }
        self.isCurrent = isCurrent
        isActive = true
        let request = ThumbnailRequest(url: url, kind: .image, maxPixelSize: ImageZoomView.baseMaxPixelSize)
        operation = Task { [weak self] in
            do {
                let image = await cache.image(for: request)
                guard !Task.isCancelled, isCurrent() else { return }
                guard let image else { throw CocoaError(.fileReadCorruptFile) }
                let result = try await analyze(image)
                guard !Task.isCancelled, isCurrent(), let self else { return }
                self.imageSize = CGSize(width: image.width, height: image.height)
                self.result = result
            } catch {
                guard !Task.isCancelled, isCurrent(), let self else { return }
                stop()
                message = String(localized: "Não foi possível analisar a imagem.")
            }
        }
        return operation
    }

    func stop() {
        operation?.cancel()
        operation = nil
        isActive = false
        isCreating = false
        result = nil
        message = nil
        choices = []
        overlay = nil
        isCurrent = { false }
        create = nil
    }

    func escape() -> Bool {
        guard isActive else { return false }
        if let overlay, overlay.hasActiveTextSelection || !overlay.highlightedSubjects.isEmpty || !choices.isEmpty {
            overlay.resetSelection()
            overlay.highlightedSubjects = []
            choices = []
            message = nil
        } else {
            stop()
        }
        return true
    }

    func copyTranscript() {
        guard isCurrent(), let text = result?.transcript, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @discardableResult
    func createCard(at point: CGPoint? = nil, subject: Subject? = nil) -> Task<Void, Never>? {
        guard let overlay, let create, !isCreating, isCurrent() else { return nil }
        isCreating = true
        choices = []
        message = nil
        operation = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { isCreating = false } }
            guard !Task.isCancelled, isCurrent() else { return }
            var selected = overlay.highlightedSubjects
            if let subject {
                selected = [subject]
            } else if let point, let hit = await overlay.subject(at: point) {
                selected = [hit]
            }
            guard !Task.isCancelled, isCurrent() else { return }
            if selected.isEmpty {
                let subjects = await overlay.subjects
                guard !Task.isCancelled, isCurrent() else { return }
                guard subjects.count == 1 else {
                    choices = subjects.sorted { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) }
                    message = subjects.isEmpty ? String(localized: "Nenhum recorte encontrado.") : nil
                    return
                }
                selected = subjects
            }
            do {
                let image = try await overlay.image(for: selected)
                guard !Task.isCancelled, isCurrent() else { return }
                guard let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                await commitSubjectPixels(pixels, using: create)
            } catch {
                guard !Task.isCancelled, isCurrent() else { return }
                message = String(localized: "Não foi possível adicionar o recorte.")
            }
        }
        return operation
    }

    func commitSubjectPixels(_ pixels: CGImage, using create: (CGImage) async throws -> CreationOutcome) async {
        do {
            let outcome = try await create(pixels)
            guard !Task.isCancelled, isCurrent() else { return }
            switch outcome {
            case .created:
                message = String(localized: "Recorte adicionado ao mural.")
            case .busy:
                // A sessão já comunicou o motivo de recusa enquanto outra importação termina.
                break
            case .failed:
                message = String(localized: "Não foi possível adicionar o recorte.")
            }
        } catch {
            guard !Task.isCancelled, isCurrent() else { return }
            message = String(localized: "Não foi possível adicionar o recorte.")
        }
    }
}
