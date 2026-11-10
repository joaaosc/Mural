import SwiftUI

/// A seta que expande (→) ou recolhe (←) um item da barra lateral, como nas listas do Finder.
enum DisclosureArrow {
    case left
    case right

    /// A seta só age quando muda o estado: → expande o recolhido e ← recolhe o expandido; no resto ela passa adiante.
    func toggles(isExpanded: Bool) -> Bool {
        switch self {
        case .right: !isExpanded
        case .left: isExpanded
        }
    }

    func perform(isExpanded: Bool, isEnabled: Bool, toggle: () -> Void) -> KeyPress.Result {
        guard isEnabled, toggles(isExpanded: isExpanded) else { return .ignored }
        toggle()
        return .handled
    }
}

extension View {
    /// → expande e ← recolhe quando este controle tem o teclado (cabeçalhos de seção e linhas de mural da barra lateral). Só vale
    /// para quem navega pelo teclado: sem "Acesso total pelo teclado" os botões não entram na sequência do Tab.
    func disclosureKeys(isExpanded: Bool, isEnabled: Bool = true, toggle: @escaping () -> Void) -> some View {
        onKeyPress(.rightArrow) { DisclosureArrow.right.perform(isExpanded: isExpanded, isEnabled: isEnabled, toggle: toggle) }
            .onKeyPress(.leftArrow) { DisclosureArrow.left.perform(isExpanded: isExpanded, isEnabled: isEnabled, toggle: toggle) }
    }
}
