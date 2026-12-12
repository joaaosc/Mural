import AppKit
import Carbon.HIToolbox
import SwiftUI
import WebKit

/// Vira as páginas do livro pelo teclado (← →, espaço e ⇧espaço) e pelo deslizar horizontal de dois dedos: uma página por gesto.
///
/// Fica por cima da página, como o `CoverflowSwipe`: só a rolagem acha esta vista, então o clique nos links e a seleção do
/// texto atravessam até o livro. As teclas chegam por um monitor local da janela, porque depois de um clique no texto o foco
/// do teclado fica no `WebView`, que engoliria as setas.
struct BookPageInput: NSViewRepresentable {
    /// `true` avança; `false` volta.
    let onTurn: (Bool) -> Void

    func makeNSView(context: Context) -> InputView {
        InputView(onTurn: onTurn)
    }

    func updateNSView(_ nsView: InputView, context: Context) {
        nsView.onTurn = onTurn
    }

    final class InputView: NSView {
        var onTurn: (Bool) -> Void
        private var monitor: Any?
        private var accumulator = SwipeAccumulator()
        /// O gesto de agora já virou uma página: o resto dele (e a inércia) não vira outra.
        private var turnedInGesture = false

        init(onTurn: @escaping (Bool) -> Void) {
            self.onTurn = onTurn
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard NSApp.currentEvent?.type == .scrollWheel else { return nil }
            return super.hitTest(point)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let forward = self.direction(of: event) else { return event }
                self.onTurn(forward)
                return nil
            }
        }

        isolated deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }

        override func scrollWheel(with event: NSEvent) {
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                accumulator.reset()
                turnedInGesture = false
            }
            guard event.momentumPhase.isEmpty, !turnedInGesture else { return }
            let steps = accumulator.add(
                deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY, isPrecise: event.hasPreciseScrollingDeltas)
            guard steps != 0 else { return }
            // Na roda do mouse (sem fases) cada passo vira uma página; no trackpad, uma por gesto.
            turnedInGesture = event.hasPreciseScrollingDeltas
            onTurn(steps > 0)
        }

        /// Quem fica com a tecla: a página só a trata quando o foco está no livro (o `WKWebView`, depois de um clique no texto) ou
        /// em lugar nenhum. Botão, lista, campo e o controle que a Tab acompanha ficam com a tecla (espaço aciona o botão focado).
        ///
        /// - Parameter isKeyboardNavigating: a pessoa anda pelos controles com a Tab (`KeyboardNavigation`). O foco dos controles
        ///   do SwiftUI mora na vista raiz, que não os distingue da página; só a Tab diz que ele está num controle.
        static func pageOwnsKeys(firstResponder: NSResponder?, window: NSWindow, isKeyboardNavigating: Bool) -> Bool {
            guard let view = firstResponder as? NSView else { return firstResponder == nil || firstResponder === window }
            if sequence(first: view, next: \.superview).contains(where: { $0 is WKWebView }) { return true }
            if view is NSControl || view is NSText { return false }
            return !isKeyboardNavigating
        }

        /// `nil` quando a tecla não é de virar página nesta janela: outra janela, folha aberta ou o foco fora do livro.
        private func direction(of event: NSEvent) -> Bool? {
            guard let window, event.window === window, window.attachedSheet == nil,
                Self.pageOwnsKeys(
                    firstResponder: window.firstResponder, window: window,
                    isKeyboardNavigating: KeyboardNavigation.shared.isActive)
            else { return nil }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.numericPad, .function, .capsLock])
            switch Int(event.keyCode) {
            case kVK_LeftArrow where modifiers.isEmpty: return false
            case kVK_RightArrow where modifiers.isEmpty: return true
            case kVK_Space where modifiers.isEmpty: return true
            case kVK_Space where modifiers == .shift: return false
            default: return nil
            }
        }
    }
}
