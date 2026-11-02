import CoreGraphics
import Testing

@testable import Mural

/// A largura pedida à faixa de abas: acompanha a janela, desconta a barra lateral e o Compartilhar do iCloud, e nunca fica
/// abaixo do mínimo.
@Suite("Largura da faixa de abas")
@MainActor
struct ToolbarLayoutTests {
    private let sidebar = MuralsSidebar.width

    @Test("A faixa cresce junto com a janela")
    func growsWithTheWindow() {
        let narrow = ToolbarLayout.stripWidth(windowWidth: 1024, sidebarWidth: sidebar, hasICloudShare: false)
        let wide = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: sidebar, hasICloudShare: false)
        #expect(wide - narrow == 216)
    }

    @Test("A barra lateral aberta tira da faixa o espaço que ocupa")
    func openSidebarTakesItsSpace() {
        let closed = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: nil, hasICloudShare: false)
        let open = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: sidebar, hasICloudShare: false)
        #expect(closed > open)
        #expect(closed - open == ToolbarLayout.leadingEdgeOpen(sidebarWidth: sidebar) - ToolbarLayout.leadingEdgeClosed)
    }

    @Test("O Compartilhar do iCloud reserva a largura dele")
    func iCloudShareReservesItsWidth() {
        let without = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: sidebar, hasICloudShare: false)
        let with = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: sidebar, hasICloudShare: true)
        #expect(without - with == ToolbarLayout.iCloudShareWidth)
    }

    @Test("Em janela estreita a faixa fica no mínimo, nunca negativa")
    func neverBelowTheMinimum() {
        for width in stride(from: CGFloat(0), through: 900, by: 50) {
            for share in [false, true] {
                let strip = ToolbarLayout.stripWidth(windowWidth: width, sidebarWidth: sidebar, hasICloudShare: share)
                #expect(strip >= ToolbarLayout.minimumStripWidth, "largura \(width), iCloud \(share)")
            }
        }
    }

    @Test("A janela padrão de 1240 pt dá espaço folgado às abas")
    func defaultWindowHasRoomForTabs() {
        let strip = ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: sidebar, hasICloudShare: true)
        #expect(strip >= 3 * BoardTabStrip.minimumTabWidth)
    }

    // Valores absolutos medidos na janela de 1240 pt, com a barra lateral de 240 pt: a conta não pode derivar sem que estes
    // testes percebam. faixa = janela - início dos itens - 245 (esquerda) - 320 (direita) - 40 (folgas); o início é 140 com
    // a barra lateral fechada e 249 (240 + 1 + 8) com ela aberta.

    @Test("A 1240 pt, barra lateral aberta, sem iCloud: 386 pt")
    func absoluteOpenWithoutICloud() {
        #expect(ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: 240, hasICloudShare: false) == 386)
    }

    @Test("A 1240 pt, barra lateral aberta, com iCloud: 341 pt")
    func absoluteOpenWithICloud() {
        #expect(ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: 240, hasICloudShare: true) == 341)
    }

    @Test("A 1240 pt, barra lateral fechada: 495 pt")
    func absoluteClosed() {
        #expect(ToolbarLayout.stripWidth(windowWidth: 1240, sidebarWidth: nil, hasICloudShare: false) == 495)
    }

    @Test("A 1024 pt: 279 pt com a barra lateral fechada, 170 pt com ela aberta")
    func absoluteAt1024() {
        #expect(ToolbarLayout.stripWidth(windowWidth: 1024, sidebarWidth: nil, hasICloudShare: false) == 279)
        #expect(ToolbarLayout.stripWidth(windowWidth: 1024, sidebarWidth: 240, hasICloudShare: false) == 170)
    }

    @Test("A largura da barra lateral usada nas contas é a real")
    func sidebarWidthMatches() {
        #expect(MuralsSidebar.width == 240)
    }
}
