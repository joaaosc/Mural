import CoreGraphics

/// A conta de espaço da barra da janela, sem depender de view: quais itens opcionais cabem na largura da janela e onde fica
/// a faixa de abas. O sistema decidiria sozinho quais itens mandar ao menu de transbordo, e um item que sai de lá nem sempre
/// volta; por isso a presença dos opcionais é decidida aqui, por limiares fixos, e a faixa reserva a largura dos itens
/// presentes em vez de ocupar todo o espaço sobrando.
enum ToolbarLayout {
    /// Largura dos semáforos com a margem da janela, à esquerda dos itens da barra.
    static let windowControlsWidth: CGFloat = 82
    /// Respiro entre o último item à direita e a borda da janela.
    static let trailingMargin: CGFloat = 28
    /// Folga extra na volta de um item: ele sai abaixo do limiar, mas só volta 20 pt acima, para a janela não piscar quando
    /// a largura oscila em torno do limiar.
    static let hysteresis: CGFloat = 20
    /// Menor largura que a faixa de abas aceita. Abaixo disso ela some em vez de virar um traço.
    static let minimumStripWidth: CGFloat = 120

    /// Os itens que somem em janela estreita, do primeiro a sair ao último, com a largura da janela abaixo da qual saem.
    static let optionalThresholds: [(slot: ToolbarSlot, width: CGFloat)] = [
        (.help, 1040),
        (.info, 1000),
        (.theme, 940),
        (.zoom, 880),
    ]

    /// Quais itens opcionais ficam na barra nesta largura. `current` é o que estava à mostra: quem já está sai abaixo do
    /// limiar; quem saiu só volta acima do limiar mais a histerese.
    static func optionalSlots(windowWidth: CGFloat, current: Set<ToolbarSlot>) -> Set<ToolbarSlot> {
        var result = Set<ToolbarSlot>()
        for (slot, threshold) in optionalThresholds {
            let limit = current.contains(slot) ? threshold : threshold + hysteresis
            if windowWidth >= limit { result.insert(slot) }
        }
        return result
    }

    /// Largura nominal do conteúdo de cada item, usada enquanto ele ainda não foi medido (no primeiro layout as medidas
    /// são zero). Valores de uma medição real (zoom 196, botões 36, "+" 44); a medida de verdade a substitui assim que existe.
    static func nominalWidth(of slot: ToolbarSlot) -> CGFloat {
        switch slot {
        case .zoom: 200
        case .history: 80
        // Compartilhar não pôde ser medido (só aparece com mural salvo e iCloud ligado, o que os testes de interface não
        // têm): vale a largura do "+", que usa o mesmo botão do sistema.
        case .newBoard, .share: 44
        default: 36
        }
    }

    /// O espaço que o item reserva na barra, com a cápsula em volta: a medida quando há, senão a nominal.
    static func reservedWidth(of slot: ToolbarSlot, measured: CGFloat) -> CGFloat {
        (measured > 0 ? measured : nominalWidth(of: slot)) + slot.chrome
    }

    /// A posição e a largura da faixa de abas na barra.
    struct StripFrame: Equatable {
        /// Onde o item da faixa começa na janela.
        var originX: CGFloat
        /// Largura do item da faixa na barra, incluindo o recuo sobre a barra lateral.
        var itemWidth: CGFloat
        /// Recuo inicial: as abas começam depois da barra lateral aberta e da linha divisória.
        var leadingInset: CGFloat
        /// Largura das abas em si.
        var stripWidth: CGFloat
    }

    /// - Parameters:
    ///   - leading: larguras reservadas (com a cápsula) dos itens à esquerda da faixa.
    ///   - trailing: larguras reservadas dos itens à direita, os presentes e não só os à mostra.
    ///   - sidebarEdge: onde as abas devem começar quando a barra lateral está aberta (largura, divisória e vão); `nil` sem ela.
    static func stripFrame(
        windowWidth: CGFloat, leading: [CGFloat], trailing: [CGFloat], sidebarEdge: CGFloat? = nil
    ) -> StripFrame {
        let originX = windowControlsWidth + leading.reduce(0, +)
        let itemWidth = max(0, windowWidth - originX - trailing.reduce(0, +) - trailingMargin)
        let inset = sidebarEdge.map { max(0, $0 - originX) } ?? 0
        return StripFrame(
            originX: originX, itemWidth: itemWidth, leadingInset: inset, stripWidth: max(0, itemWidth - inset))
    }
}
