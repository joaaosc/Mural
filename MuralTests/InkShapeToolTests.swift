import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// As formas do menu Desenhar no app: a escolha na caixa de ferramentas, o estilo herdado da última ferramenta, as teclas e
/// os pontos que o arrasto gera.
@Suite("Formas do menu Desenhar no mural")
@MainActor
struct InkShapeToolTests {
    private func makeToolbox() throws -> (InkToolbox, UserDefaults, String) {
        let name = "MuralInkShapeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return (InkToolbox(defaults: defaults), defaults, name)
    }

    @Test("Escolher uma forma liga o modo dela, com o estilo e a largura da última ferramenta de desenho")
    func shapeUsesTheLastToolStyle() throws {
        let (ink, defaults, name) = try makeToolbox()
        defer { defaults.removePersistentDomain(forName: name) }
        ink.select(.marker)
        ink.setWidthLevel(.thick)
        ink.select(.arrow)
        #expect(ink.mode == .shape(.arrow))
        #expect(ink.shape == .arrow)
        #expect(ink.tool == nil, "com uma forma não há ferramenta de mão livre ativa")
        #expect(ink.strokeTool == .marker)
        #expect(ink.width == InkWidthLevel.thick.width(for: .marker))
        #expect(ink.isActive)
        #expect(InkPanelTool(mode: ink.mode) == nil, "a fileira das ferramentas fica sem marca; a das formas marca a seta")
    }

    @Test("Cada forma tem tecla própria, sem repetir as das ferramentas e a do apagador")
    func shapeKeysAreUnique() {
        let toolKeys = InkTool.allCases.map(\.shortcutKey) + [InkWording.eraserKey]
        let shapeKeys = InkShapes.Kind.allCases.map(\.shortcutKey)
        #expect(Set(shapeKeys).count == shapeKeys.count)
        #expect(Set(shapeKeys).isDisjoint(with: toolKeys))
        #expect(InkShapes.Kind.allCases.allSatisfy { !$0.menuTitle.isEmpty && !$0.systemImage.isEmpty && !$0.hint.isEmpty })
    }

    @Test("O aviso falado diz a forma ligada")
    func announcementNamesTheShape() {
        #expect(InkWording.announcement(for: .shape(.rectangle)) == "Retângulo ligado")
        #expect(InkWording.announcement(for: .shape(.curve)) == "Curva ligada")
    }

    @Test("A curva passa pelo ponto mais alto do arrasto, no meio do caminho")
    func curvePassesThroughThePeak() {
        let start = CGPoint(x: 0, y: 0)
        let end = CGPoint(x: 200, y: 0)
        let samples = [CGPoint(x: 40, y: -30), CGPoint(x: 100, y: -80), CGPoint(x: 160, y: -20), end]
        let peak = InkInputLayer.peak(of: samples, from: start, to: end)
        #expect(peak == CGPoint(x: 100, y: -80))
        let points = InkInputLayer.shapePoints(
            .curve, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 200, y: 0), peak: BoardPoint(x: 100, y: -80),
            constrained: false, width: 2)
        #expect(points.first == BoardPoint(x: 0, y: 0))
        #expect(points.last == BoardPoint(x: 200, y: 0))
        #expect(points.contains { hypot($0.x - 100, $0.y + 80) < 1 })
    }

    @Test("A curva não passa das pontas mesmo com o pico perto de uma delas (tremor no começo de um arrasto reto)")
    func curveStaysBetweenTheEnds() {
        let points = InkInputLayer.shapePoints(
            .curve, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 200, y: 0), peak: BoardPoint(x: 5, y: -0.5),
            constrained: false, width: 2)
        #expect(points.allSatisfy { $0.x >= -1e-9 && $0.x <= 200 + 1e-9 }, "a curva fica entre as pontas")
        #expect(points.allSatisfy { abs($0.y) <= 0.5 + 1e-9 }, "um tremor de 0,5 pt não vira barriga")
    }

    @Test("Com Shift o retângulo é quadrado e a linha anda em 45°")
    func shiftConstrains() {
        let square = InkInputLayer.shapePoints(
            .rectangle, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 100, y: 40), peak: nil, constrained: true,
            width: 2)
        #expect(square.contains(BoardPoint(x: 100, y: 100)))
        let line = InkInputLayer.shapePoints(
            .line, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 100, y: 10), peak: nil, constrained: true, width: 2)
        #expect(line.allSatisfy { abs($0.y) < 1e-9 })
    }

    @Test("A ponta da seta cresce com a espessura, com um mínimo legível")
    func arrowHeadFollowsWidth() {
        func headReach(width: Double) -> Double {
            let points = InkInputLayer.shapePoints(
                .arrow, from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 300, y: 0), peak: nil, constrained: false,
                width: width)
            // Só as abas saem da linha da haste (y = 0): a mais longe delas mede a ponta.
            return points.filter { abs($0.y) > 1e-9 }.map { hypot($0.x - 300, $0.y) }.max() ?? 0
        }
        #expect(abs(headReach(width: 1) - 10) < 1e-6, "mínimo de 10 pt")
        #expect(abs(headReach(width: 6) - 24) < 1e-6, "quatro vezes a espessura")
    }
}
