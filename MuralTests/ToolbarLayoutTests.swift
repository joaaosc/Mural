import CoreGraphics
import Testing

@testable import Mural

@Suite("Conta de espaço da barra")
@MainActor
struct ToolbarLayoutTests {
    /// Todos os itens à esquerda e à direita com a largura nominal.
    private func reserved(_ slots: [ToolbarSlot]) -> [CGFloat] {
        slots.map { ToolbarLayout.reservedWidth(of: $0, measured: 0) }
    }

    private func frame(
        width: CGFloat, optional: Set<ToolbarSlot>, share: Bool, sidebarEdge: CGFloat? = nil
    ) -> ToolbarLayout.StripFrame {
        var leading: [ToolbarSlot] = [.sidebar]
        for slot in [ToolbarSlot.zoom, .theme] where optional.contains(slot) { leading.append(slot) }
        leading += [.favorite, .history]
        var trailing: [ToolbarSlot] = [.panel, .export]
        for slot in [ToolbarSlot.info, .help] where optional.contains(slot) { trailing.append(slot) }
        if share { trailing.append(.share) }
        trailing.append(.newBoard)
        return ToolbarLayout.stripFrame(
            windowWidth: width, leading: reserved(leading), trailing: reserved(trailing), sidebarEdge: sidebarEdge)
    }

    @Test("Em 1240, 1024 e 800 a faixa tem largura útil, com e sem Compartilhar")
    func stripKeepsUsefulWidth() {
        for width in [CGFloat(1240), 1024, 800] {
            let optional = ToolbarLayout.optionalSlots(windowWidth: width, current: Set(ToolbarSlot.allCases))
            for share in [false, true] {
                let strip = frame(width: width, optional: optional, share: share)
                #expect(strip.stripWidth >= ToolbarLayout.minimumStripWidth, "largura \(width), share \(share)")
                // A faixa nunca invade a margem direita: o fim dela mais os itens da direita cabe na janela.
                #expect(strip.originX + strip.itemWidth <= width - ToolbarLayout.trailingMargin)
            }
        }
    }

    @Test("Compartilhar tira largura da faixa")
    func shareNarrowsTheStrip() {
        let optional = ToolbarLayout.optionalSlots(windowWidth: 1240, current: Set(ToolbarSlot.allCases))
        let without = frame(width: 1240, optional: optional, share: false)
        let with = frame(width: 1240, optional: optional, share: true)
        #expect(without.stripWidth - with.stripWidth == ToolbarLayout.reservedWidth(of: .share, measured: 0))
    }

    @Test("Itens ausentes devolvem a largura deles à faixa")
    func absentItemsGiveSpaceBack() {
        let all = frame(width: 1240, optional: Set(ToolbarSlot.allCases), share: false)
        let none = frame(width: 1240, optional: [], share: false)
        #expect(none.stripWidth > all.stripWidth)
    }

    @Test("A medida substitui a largura nominal")
    func measuredWidthWins() {
        #expect(ToolbarLayout.reservedWidth(of: .zoom, measured: 0) == 200 + ToolbarSlot.zoom.chrome)
        #expect(ToolbarLayout.reservedWidth(of: .zoom, measured: 150) == 150 + ToolbarSlot.zoom.chrome)
    }

    @Test("Com a barra lateral aberta, as abas começam depois dela")
    func sidebarInsetPushesTheStrip() {
        let optional = ToolbarLayout.optionalSlots(windowWidth: 1240, current: Set(ToolbarSlot.allCases))
        let plain = frame(width: 1240, optional: optional, share: false)
        let withSidebar = frame(width: 1240, optional: optional, share: false, sidebarEdge: 700)
        #expect(plain.leadingInset == 0)
        #expect(withSidebar.leadingInset == 700 - withSidebar.originX)
        #expect(withSidebar.itemWidth == plain.itemWidth)
        #expect(withSidebar.stripWidth == plain.stripWidth - withSidebar.leadingInset)
    }

    @Test("Janela minúscula nunca dá largura negativa")
    func tinyWindowClampsToZero() {
        let strip = frame(width: 300, optional: Set(ToolbarSlot.allCases), share: true)
        #expect(strip.itemWidth == 0)
        #expect(strip.stripWidth == 0)
    }

    @Test("Os opcionais saem do último ao primeiro conforme a janela estreita")
    func optionalsLeaveInOrder() {
        let everything = Set(ToolbarSlot.allCases)
        #expect(ToolbarLayout.optionalSlots(windowWidth: 1240, current: everything) == [.zoom, .theme, .info, .help])
        #expect(ToolbarLayout.optionalSlots(windowWidth: 1020, current: everything) == [.zoom, .theme, .info])
        #expect(ToolbarLayout.optionalSlots(windowWidth: 960, current: everything) == [.zoom, .theme])
        #expect(ToolbarLayout.optionalSlots(windowWidth: 900, current: everything) == [.zoom])
        #expect(ToolbarLayout.optionalSlots(windowWidth: 800, current: everything).isEmpty)
    }

    @Test("A histerese evita piscar em volta do limiar")
    func hysteresisAvoidsFlicker() {
        // Quem está à mostra só sai abaixo do limiar.
        #expect(ToolbarLayout.optionalSlots(windowWidth: 1000, current: [.info]).contains(.info))
        #expect(!ToolbarLayout.optionalSlots(windowWidth: 999, current: [.info]).contains(.info))
        // Quem saiu só volta 20 pt acima do limiar.
        #expect(!ToolbarLayout.optionalSlots(windowWidth: 1019, current: []).contains(.info))
        #expect(ToolbarLayout.optionalSlots(windowWidth: 1020, current: []).contains(.info))
    }

    @Test("Estreitar em salto e alargar de novo devolve todos os itens")
    func jumpDownAndBackUp() {
        var shown = Set(ToolbarSlot.allCases)
        shown = ToolbarLayout.optionalSlots(windowWidth: 800, current: shown)
        #expect(shown.isEmpty)
        shown = ToolbarLayout.optionalSlots(windowWidth: 1240, current: shown)
        #expect(shown == [.zoom, .theme, .info, .help])
    }
}
