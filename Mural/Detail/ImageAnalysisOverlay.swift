import SwiftUI
import VisionKit

struct ImageAnalysisOverlay: NSViewRepresentable {
    let state: ImageDetailAnalysis
    let result: ImageAnalysis
    let canCreate: Bool

    func makeCoordinator() -> Coordinator { Coordinator(state) }

    func makeNSView(context: Context) -> ImageAnalysisOverlayView {
        let overlay = ImageAnalysisOverlayView(context.coordinator)
        overlay.preferredInteractionTypes = [.textSelection, .imageSubject]
        state.overlay = overlay
        return overlay
    }

    func updateNSView(_ overlay: ImageAnalysisOverlayView, context: Context) {
        context.coordinator.canCreate = canCreate
        if overlay.analysis !== result {
            overlay.analysis = result
            overlay.setContentsRectNeedsUpdate()
        }
    }

    static func dismantleNSView(_ overlay: ImageAnalysisOverlayView, coordinator: Coordinator) {
        overlay.delegate = nil
        overlay.resetSelection()
        overlay.highlightedSubjects = []
        overlay.analysis = nil
        if coordinator.state.overlay === overlay { coordinator.state.overlay = nil }
    }

    static func contentsRect(image: CGSize, bounds: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / image.width, bounds.height / image.height)
        let width = image.width * scale / bounds.width
        let height = image.height * scale / bounds.height
        return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    final class Coordinator: ImageAnalysisOverlayViewDelegate {
        let state: ImageDetailAnalysis
        var canCreate = false

        init(_ state: ImageDetailAnalysis) { self.state = state }

        func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect {
            ImageAnalysisOverlay.contentsRect(image: state.imageSize, bounds: overlayView.bounds.size)
        }

        func overlayView(
            _ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
            forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes
        ) -> Bool {
            state.isActive && !state.isCreating
        }

        func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldHandleKeyDownEvent event: NSEvent) -> Bool {
            if event.keyCode == 53 { return false }
            guard event.modifierFlags.contains(.command) else { return true }
            return ["a", "c"].contains(event.charactersIgnoringModifiers?.lowercased() ?? "")
        }

        func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {
            guard overlayView.hasActiveTextSelection, let window = overlayView.window,
                window.firstResponder !== overlayView
            else { return }
            window.makeFirstResponder(overlayView)
        }

        func overlayView(
            _ overlayView: ImageAnalysisOverlayView, updatedMenuFor menu: NSMenu, for event: NSEvent, at point: CGPoint
        ) -> NSMenu {
            guard canCreate, !state.isCreating else { return menu }
            let item = MenuAction.item(String(localized: "Colar recorte como novo cartão")) { [weak state, weak overlayView] in
                guard let state, let overlayView, state.overlay === overlayView else { return }
                state.createCard(at: point)
            }
            menu.insertItem(item, at: 0)
            return menu
        }
    }
}
