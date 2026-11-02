import SwiftUI

/// Os itens fixos da barra da janela, em ordem de aparecimento. Cada um mede a própria largura e a faixa de
/// abas usa a soma para saber quanto espaço sobra.
enum ToolbarSlot: Hashable, CaseIterable {
    case sidebar
    case zoom
    case theme
    case favorite
    case history
    case share
    case newBoard
}

/// Larguras medidas dos itens da barra. Um item que sai da barra (menu de transbordo) é removido da hierarquia
/// e zera a própria medida, então a soma só conta o que está à mostra.
struct ToolbarWidths: Equatable {
    private var values: [ToolbarSlot: CGFloat] = [:]

    subscript(slot: ToolbarSlot) -> CGFloat {
        get { values[slot] ?? 0 }
        set { values[slot] = newValue }
    }
}

extension View {
    /// Informa a largura desta view à janela, e a zera quando ela some da barra.
    func measuredToolbarWidth(_ slot: ToolbarSlot, into widths: Binding<ToolbarWidths>) -> some View {
        onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            widths.wrappedValue[slot] = $0
        }
        .onDisappear { widths.wrappedValue[slot] = 0 }
    }
}
