import AppKit
import PDFKit

/// O `PDFView` da página de PDF com os itens de destaque no topo do menu de contexto. O `PDFView` monta esse menu sozinho e não
/// tem delegado para ele: acrescentar itens exige a subclasse.
final class HighlightingPDFView: PDFView {
    /// Os itens de destaque para o clique com o botão direito neste ponto (na view); vazio quando não há o que destacar ali.
    var highlightMenuItems: ((NSPoint) -> [NSMenuItem])?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let items = highlightMenuItems?(convert(event.locationInWindow, from: nil)) ?? []
        guard !items.isEmpty else { return menu }
        for (offset, item) in (items + [.separator()]).enumerated() {
            menu.insertItem(item, at: offset)
        }
        return menu
    }
}

/// O alvo de um item do menu de contexto, que roda uma closure: o menu é montado na hora, sem um método por ação.
final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc private func run(_ sender: Any?) {
        handler()
    }

    /// O item já ligado à ação. O alvo de um `NSMenuItem` é fraco: o item segura a ação em `representedObject`.
    static func item(_ title: String, image: NSImage? = nil, isOn: Bool = false, handler: @escaping () -> Void) -> NSMenuItem {
        let action = MenuAction(handler)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
        item.target = action
        item.representedObject = action
        item.image = image
        if image != nil { item.preferredImageVisibility = .visible }
        item.state = isOn ? .on : .off
        return item
    }
}
