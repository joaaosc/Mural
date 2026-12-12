import AppKit
import Carbon.HIToolbox
import Observation

/// Diz se a pessoa está andando pelos controles com o teclado: Tab liga, clique desliga. Com o Teclado Completo, o cartão aberto
/// com o mouse pode receber o foco ao voltar; este estado separa esse foco, que não deve aparecer, do foco que a pessoa acompanha.
@Observable
final class KeyboardNavigation {
    static let shared = KeyboardNavigation()

    private(set) var isActive = false
    @ObservationIgnored private var monitor: Any?

    /// Passa a acompanhar os eventos de todas as janelas do app, sem consumir nenhum.
    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] event in
            self?.observe(event)
            return event
        }
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    func observe(_ event: NSEvent) {
        guard event.type == .keyDown else {
            isActive = false
            return
        }
        // Dentro de um texto, Tab é digitação. Só ele conta: Esc volta e as setas rolam, sem mudar de controle.
        if Int(event.keyCode) == kVK_Tab, !(event.window?.firstResponder is NSText) { isActive = true }
    }
}
