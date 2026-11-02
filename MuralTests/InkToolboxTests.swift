import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// As ferramentas de desenho de uma janela: espessuras, cores recentes, o que fica nas preferências e o cache de caminhos.
@Suite("Ferramentas de desenho")
@MainActor
struct InkToolboxTests {
    /// Preferências só deste teste, apagadas no fim.
    private func makeDefaults() throws -> (UserDefaults, String) {
        let name = "MuralInkTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return (defaults, name)
    }

    @Test("Fina, média e grossa são 1/3, 2/3 e a faixa inteira de cada ferramenta; a média é a largura padrão")
    func widthLevelsSplitTheUsefulRange() {
        #expect(InkTool.allCases.map { InkWidthLevel.fine.width(for: $0) } == [1, 3, 8])
        #expect(InkTool.allCases.map { InkWidthLevel.medium.width(for: $0) } == InkTool.allCases.map(\.defaultWidth))
        #expect(InkTool.allCases.map { InkWidthLevel.thick.width(for: $0) } == [3, 9, 24])
        for tool in InkTool.allCases {
            for level in InkWidthLevel.allCases {
                #expect(InkStroke.widthRange.contains(level.width(for: tool)), "\(level) de \(tool) cabe na faixa do traço")
            }
        }
    }

    @Test("A ferramenta ativa começa desligada; escolher e desligar mudam o modo, e a última ferramenta fica lembrada")
    func modeAndLastTool() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let toolbox = InkToolbox(defaults: defaults)
        #expect(toolbox.mode == nil && !toolbox.isActive)

        toolbox.select(.highlighter)
        #expect(toolbox.tool == .highlighter && toolbox.isActive && !toolbox.isErasing)
        #expect(toolbox.width == 16)
        toolbox.selectEraser()
        #expect(toolbox.isErasing && toolbox.tool == nil)
        toolbox.deactivate()
        #expect(!toolbox.isActive)

        // Uma janela nova começa sem ferramenta, mas com a última lembrada.
        let next = InkToolbox(defaults: defaults)
        #expect(next.mode == nil)
        #expect(next.lastTool == .highlighter)
    }

    @Test("Cor e espessura ficam nas preferências; só as cores de fora da paleta entram nas recentes, sem repetir, até 5")
    func colorsAndRecents() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let toolbox = InkToolbox(defaults: defaults)
        #expect(toolbox.color == .black && toolbox.widthLevel == .medium)

        let red = try #require(InkPalette.swatches.first { $0.name == "Vermelho" }).color
        toolbox.choose(red)
        #expect(toolbox.color == red)
        #expect(toolbox.recentColors.isEmpty, "a cor fixa não entra nas recentes")

        let customs = (1...6).map { InkColor(red: UInt8($0 * 20), green: 10, blue: 200) }
        for color in customs { toolbox.choose(color) }
        toolbox.choose(customs[3])
        #expect(toolbox.recentColors.count == InkPalette.maximumRecents)
        #expect(toolbox.recentColors.first == customs[3], "a escolhida de novo volta para o começo")
        #expect(Set(toolbox.recentColors).count == toolbox.recentColors.count, "sem repetidas")
        #expect(!toolbox.recentColors.contains(customs[0]), "a mais antiga saiu")
        toolbox.setWidthLevel(.thick)

        let next = InkToolbox(defaults: defaults)
        #expect(next.color == customs[3])
        #expect(next.widthLevel == .thick)
        #expect(next.recentColors == toolbox.recentColors)
    }

    @Test("A paleta tem 12 cores com nomes e códigos diferentes; a cor do seletor vira sRGB opaco")
    func paletteAndColorConversion() throws {
        #expect(InkPalette.swatches.count == 12)
        #expect(Set(InkPalette.swatches.map(\.name)).count == 12)
        #expect(Set(InkPalette.swatches.map(\.color)).count == 12)
        let converted = try #require(InkColor(Color(.sRGB, red: 1, green: 0.5, blue: 0, opacity: 0.4)))
        #expect(converted == InkColor(red: 255, green: 128, blue: 0))
        #expect(converted.displayHex == "#FF8000")
        #expect(InkWording.strokeCount(0) == "0 traços")
        #expect(InkWording.strokeCount(1) == "1 traço")
        #expect(InkWording.strokeCount(12) == "12 traços")
    }

    // MARK: Cache de caminhos

    private static func stroke(x: Double, y: Double, tool: InkTool = .pen) -> InkStroke {
        InkStroke(
            points: [BoardPoint(x: x, y: y), BoardPoint(x: x + 40, y: y + 10), BoardPoint(x: x + 80, y: y)],
            width: tool.defaultWidth, color: .black, tool: tool
        ).normalized()
    }

    @Test("O cache devolve só os traços que cruzam a região, na ordem do mural, e repete o resultado sem refazer nada")
    func renderCacheFiltersByRegion() throws {
        let cache = InkRenderCache()
        let near = Self.stroke(x: 100, y: 100)
        let far = Self.stroke(x: 5_000, y: 5_000)
        let behind = Self.stroke(x: -300, y: -200, tool: .highlighter)
        let ink = [behind, near, far]
        let region = try #require(InkRenderCache.region(around: CGRect(x: -100, y: -100, width: 600, height: 400)))
        #expect(region == CGRect(x: -280, y: -220, width: 960, height: 640))

        let visible = cache.visible(ink, in: region)
        #expect(visible.entries.map(\.stroke.id) == [behind.id, near.id], "a folga à esquerda e acima da origem também conta")
        #expect(visible.hasHighlighter && visible.hasOpaque)
        #expect(cache.visible(ink, in: region).token == visible.token, "mesma tinta e mesma região: o mesmo resultado")

        let more = ink + [Self.stroke(x: 200, y: 150)]
        let after = cache.visible(more, in: region)
        #expect(after.token != visible.token)
        #expect(after.entries.count == 3)
        #expect(InkRenderCache.region(around: .zero) == nil, "sem a janela medida não há região")
    }

    @Test("O caminho de um pingo (um ponto só) não é vazio, e a caixa do traço inclui a largura")
    func singlePointStrokeHasAPath() {
        let dot = InkStroke(points: [BoardPoint(x: 10, y: 10)], width: 6, color: .black, tool: .marker)
        let entry = InkRenderCache.Entry(dot)
        #expect(!entry.path.isEmpty)
        #expect(entry.bounds.contains(CGPoint(x: 12.5, y: 10)))
        #expect(entry.bounds.width >= 6)
    }
}
