import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// Quanto do mural entra na árvore de acessibilidade em cada modo, e quem entra inteiro ou como elemento leve.
@Suite("Modo de acessibilidade do mural")
@MainActor
struct CanvasAccessibilityModeTests {
    @Test("VoiceOver ou Controle por Botão montam tudo; outro cliente usa elementos leves; sem acessibilidade, só o recorte")
    func modeFollowsTheAssistiveTechnology() {
        #expect(CanvasAccessibilityMode(accessibilityEnabled: false, voiceOver: false, switchControl: false) == .culled)
        #expect(CanvasAccessibilityMode(accessibilityEnabled: true, voiceOver: false, switchControl: false) == .standIns)
        #expect(CanvasAccessibilityMode(accessibilityEnabled: true, voiceOver: true, switchControl: false) == .everything)
        #expect(CanvasAccessibilityMode(accessibilityEnabled: true, voiceOver: false, switchControl: true) == .everything)
        #expect(CanvasAccessibilityMode(accessibilityEnabled: true, voiceOver: true, switchControl: true) == .everything)
        // O leitor de tela manda mesmo que o valor geral chegue atrasado.
        #expect(CanvasAccessibilityMode(accessibilityEnabled: false, voiceOver: true, switchControl: false) == .everything)
        #expect(!CanvasAccessibilityMode.culled.keepsEveryItem)
        #expect(CanvasAccessibilityMode.standIns.keepsEveryItem)
        #expect(CanvasAccessibilityMode.everything.keepsEveryItem)
    }

    @Test("Com um cliente comum e a viewport menor que o mural, os inteiros são os do recorte e os leves são o resto, sem repetição")
    func standInsAreEverythingOutsideTheCulledSet() {
        let (items, freeTexts) = Self.grid()
        let viewport = CGRect(x: 500, y: 500, width: 200, height: 100)
        let snapshot = Self.snapshot(items: items, freeTexts: freeTexts, viewport: viewport, mode: .standIns)

        let culled = CanvasRenderCulling.visibleItems(items, in: viewport).map(\.id)
        let full = snapshot.items.filter { !snapshot.isStandIn(item: $0.id, mode: .standIns) }.map(\.id)
        let light = snapshot.items.filter { snapshot.isStandIn(item: $0.id, mode: .standIns) }.map(\.id)
        #expect(full == culled)
        #expect(!full.isEmpty && !light.isEmpty)
        #expect(Set(light) == Set(items.map(\.id)).subtracting(culled))
        #expect(Set(full).isDisjoint(with: light))
        #expect(full.count + light.count == items.count)
        #expect(Set(snapshot.items.map(\.id)).count == snapshot.items.count, "nenhum item repetido na lista")
        #expect(snapshot.items == items, "a lista segue a ordem do mural")

        let culledTexts = CanvasRenderCulling.visibleFreeTexts(freeTexts, in: viewport).map(\.id)
        let fullTexts = snapshot.freeTexts.filter { !snapshot.isStandIn(freeText: $0.id, mode: .standIns) }.map(\.id)
        let lightTexts = snapshot.freeTexts.filter { snapshot.isStandIn(freeText: $0.id, mode: .standIns) }.map(\.id)
        #expect(fullTexts == culledTexts)
        #expect(!fullTexts.isEmpty && !lightTexts.isEmpty)
        #expect(Set(lightTexts) == Set(freeTexts.map(\.id)).subtracting(culledTexts))
        #expect(fullTexts.count + lightTexts.count == freeTexts.count)
    }

    @Test("O cartão arrastado (sempre montado) fica inteiro mesmo fora do recorte")
    func alwaysRenderedStaysFull() {
        let (items, freeTexts) = Self.grid()
        let far = items[items.count - 1]
        let snapshot = Self.snapshot(
            items: items, freeTexts: freeTexts, viewport: CGRect(x: 0, y: 0, width: 100, height: 100), mode: .standIns,
            alwaysItems: [far.id])
        #expect(!snapshot.isStandIn(item: far.id, mode: .standIns))
    }

    @Test("Com VoiceOver, todos inteiros; sem acessibilidade, só o recorte, sem elementos leves")
    func otherModesHaveNoStandIns() {
        let (items, freeTexts) = Self.grid()
        let viewport = CGRect(x: 500, y: 500, width: 200, height: 100)
        let everything = Self.snapshot(items: items, freeTexts: freeTexts, viewport: viewport, mode: .everything)
        #expect(everything.items == items)
        #expect(everything.freeTexts == freeTexts)
        #expect(everything.items.allSatisfy { !everything.isStandIn(item: $0.id, mode: .everything) })
        #expect(everything.freeTexts.allSatisfy { !everything.isStandIn(freeText: $0.id, mode: .everything) })

        let culled = Self.snapshot(items: items, freeTexts: freeTexts, viewport: viewport, mode: .culled)
        #expect(culled.items.map(\.id) == CanvasRenderCulling.visibleItems(items, in: viewport).map(\.id))
        #expect(culled.items.count < items.count)
        #expect(culled.items.allSatisfy { !culled.isStandIn(item: $0.id, mode: .culled) })
    }

    /// Quantos cartões ficam inteiros com um cliente de acessibilidade comum (o XCTest): antes, todos (`forceAll`); agora, só os
    /// do recorte. Os dois murais das medições: o de exemplo numa janela de 600 × 800 pt com o mural a 250 % (240 × 320 pt do
    /// mural à vista, no canto de cima), e a fixture de desempenho na janela padrão (1240 × 800 pt, zoom 1) aberta no meio.
    @Test("Contagem de cartões inteiros: mural de exemplo na janela pequena e fixture na janela padrão")
    func fullCardCounts() {
        let sample = SampleBoard.make().items.filter { $0.parentID == nil }
        let fixture = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent50).items.filter { $0.parentID == nil }
        let extent = fixture.reduce(CGRect.null) { bounds, item in
            let size = BoardLayout.size(of: item)
            return bounds.union(CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height))
        }
        let scenarios: [(name: String, items: [BoardItem], viewport: CGRect)] = [
            ("exemplo, janela 600 × 800 a 250 %", sample, CGRect(x: 0, y: 0, width: 240, height: 320)),
            ("fixture, janela 1240 × 800 a 100 %", fixture, CGRect(x: extent.midX - 620, y: extent.midY - 400, width: 1_240, height: 800)),
        ]
        for scenario in scenarios {
            let before = Self.snapshot(items: scenario.items, freeTexts: [], viewport: scenario.viewport, mode: .everything)
            let after = Self.snapshot(items: scenario.items, freeTexts: [], viewport: scenario.viewport, mode: .standIns)
            let fullBefore = before.items.filter { !before.isStandIn(item: $0.id, mode: .everything) }.count
            let fullAfter = after.items.filter { !after.isStandIn(item: $0.id, mode: .standIns) }.count
            print("Cartões inteiros (\(scenario.name)): antes \(fullBefore) de \(scenario.items.count), agora \(fullAfter)")
            #expect(fullBefore == scenario.items.count)
            #expect(fullAfter < fullBefore)
            #expect(after.items.count == scenario.items.count, "os de fora seguem na árvore, como elementos leves")
        }
    }

    /// 400 cartões e 40 textos livres em grade, a 50 pt um do outro: bem maior que a viewport dos testes.
    private static func grid() -> ([BoardItem], [BoardFreeText]) {
        let items = (0..<400).map { index in
            BoardItem(
                id: UUID(), kind: .sticky, title: "\(index)", position: BoardPoint(x: Double(index % 20) * 50, y: Double(index / 20) * 50))
        }
        let freeTexts = (0..<40).map { index in
            BoardFreeText(id: UUID(), text: "Texto \(index)", position: BoardPoint(x: Double(index % 8) * 200, y: Double(index / 8) * 300))
        }
        return (items, freeTexts)
    }

    private static func snapshot(
        items: [BoardItem], freeTexts: [BoardFreeText], viewport: CGRect, mode: CanvasAccessibilityMode, alwaysItems: Set<UUID> = []
    ) -> CanvasRenderCulling.Snapshot {
        let key = CanvasRenderCulling.Key(
            boardID: BoardID(), generation: 1, boardRevision: 1, renderViewport: viewport, alwaysRendered: alwaysItems,
            alwaysRenderedFreeTexts: [], forceAll: mode.keepsEveryItem, resizingItemID: nil, resizingFreeTextID: nil,
            resizingSize: nil)
        return CanvasRenderCulling.Cache().content(
            for: key, items: items, freeTexts: freeTexts, viewport: viewport, alwaysRendered: alwaysItems,
            alwaysRenderedFreeTexts: [], forceAll: mode.keepsEveryItem, itemSizes: [:], freeTextSizes: [:])
    }
}
