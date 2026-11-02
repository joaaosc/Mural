import SwiftUI

/// Os itens da barra da janela, em ordem de aparecimento. Cada um mede a própria largura e a faixa de abas reserva a de
/// todos os presentes (ver `ToolbarLayout`).
enum ToolbarSlot: Hashable, CaseIterable {
    case sidebar
    case zoom
    case theme
    case favorite
    case history
    case panel
    case export
    case info
    case help
    case share
    case newBoard

    /// Espaço que a barra soma em volta do item, fora da largura medida: a cápsula de vidro do sistema (medido: um botão
    /// de 36 pt ocupa 54) ou, nos itens que desenham o próprio vidro, só o vão entre vizinhos.
    var chrome: CGFloat {
        switch self {
        case .sidebar, .share, .newBoard: 18
        case .zoom, .theme, .favorite, .history: 8
        case .panel, .export, .info, .help: 16
        }
    }
}

/// Larguras medidas dos itens da barra. Um item que sai da barra (por código, ou pelo menu de transbordo) é removido da
/// hierarquia e zera a medida atual; a última medida com o item à mostra fica guardada para a reserva da faixa.
struct ToolbarWidths: Equatable {
    private var values: [ToolbarSlot: CGFloat] = [:]
    private var lastShown: [ToolbarSlot: CGFloat] = [:]

    subscript(slot: ToolbarSlot) -> CGFloat {
        get { values[slot] ?? 0 }
        set {
            values[slot] = newValue
            if newValue > 0 { lastShown[slot] = newValue }
        }
    }

    /// A última largura com o item à mostra, mesmo que ele esteja no menu de transbordo agora. A faixa de abas usa esta para os
    /// itens da direita: se ela crescesse quando um deles sai da barra, o espaço que ele deixou voltaria a faltar e a barra
    /// o esconderia de novo (e à própria faixa).
    func lastShownWidth(of slot: ToolbarSlot) -> CGFloat {
        lastShown[slot] ?? 0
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

extension View {
    /// Cápsula de vidro própria para um item da barra que esconde o fundo compartilhado do sistema. Os botões de dentro
    /// ficam sem vidro (o estilo da barra é o sem borda), então não há vidro sobre vidro.
    func toolbarGlassCapsule() -> some View {
        buttonStyle(.borderless)
            .labelStyle(.iconOnly)
            .padding(.horizontal, 4)
            .frame(minWidth: 36, minHeight: 36)
            .glassEffect(.regular, in: .capsule)
    }
}
