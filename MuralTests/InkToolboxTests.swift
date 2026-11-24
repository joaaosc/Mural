import AppKit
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

    @Test("Cor escolhida sem lembrar não entra nas recentes; rememberRecent entra, e fixas nunca")
    func recentsOnlyWhenRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "InkToolboxTests.recents"))
        defaults.removePersistentDomain(forName: "InkToolboxTests.recents")
        let toolbox = InkToolbox(defaults: defaults)
        let custom = InkColor(red: 10, green: 20, blue: 30)
        toolbox.choose(custom, remembersRecent: false)
        #expect(toolbox.color == custom)
        #expect(toolbox.recentColors.isEmpty)
        toolbox.rememberRecent(custom)
        #expect(toolbox.recentColors == [custom])
        toolbox.rememberRecent(.black)
        #expect(toolbox.recentColors == [custom], "cores fixas não entram")
    }

    @Test("NSColor do painel do sistema vira sRGB opaco e volta igual")
    func nsColorConversion() throws {
        let color = InkColor(red: 0x12, green: 0x34, blue: 0x56)
        #expect(InkColor(nsColor: color.nsColor) == color)
        let displayP3 = NSColor(displayP3Red: 1, green: 0.5, blue: 0, alpha: 0.3)
        #expect(try #require(InkColor(nsColor: displayP3)).displayHex.count == 7)
    }

    @Test("A cor da paleta que volta do painel por outro espaço de cor fica dentro da tolerância; outra cor fica fora")
    func colorPanelEchoStaysWithinTolerance() throws {
        for swatch in InkPalette.swatches {
            // O seletor do painel guarda a cor no próprio espaço (Display P3, por exemplo) e a devolve convertida.
            let echoed = try #require(swatch.color.nsColor.usingColorSpace(.displayP3))
            let back = try #require(InkColor(nsColor: echoed))
            #expect(back.channelDistance(to: swatch.color) <= InkColorPanel.echoTolerance, "\(swatch.name)")
        }
        let yellow = InkColor(red: 0xFF, green: 0xD6, blue: 0x0A)
        #expect(InkColor(red: 0xFF, green: 0xD4, blue: 0x0B).channelDistance(to: yellow) == 2)
        #expect(InkColor(red: 0xF0, green: 0xD6, blue: 0x0A).channelDistance(to: yellow) > InkColorPanel.echoTolerance)
    }

    @Test("A paleta tem 12 cores com nomes e códigos diferentes; a cor do seletor vira sRGB opaco")
    func paletteAndColorConversion() throws {
        #expect(InkPalette.swatches.count == 12)
        #expect(Set(InkPalette.swatches.map(\.name)).count == 12)
        #expect(Set(InkPalette.swatches.map(\.color)).count == 12)
        let converted = try #require(InkColor(Color(.sRGB, red: 1, green: 0.5, blue: 0, opacity: 0.4)))
        #expect(converted == InkColor(red: 255, green: 128, blue: 0))
        #expect(converted.displayHex == "#FF8000")
        #expect(InkWording.strokeCount(0) == "", "sem tinta o mural não tem valor")
        #expect(InkWording.strokeCount(1) == "1 traço")
        #expect(InkWording.strokeCount(12) == "12 traços")
    }

    @Test("A cor recente é lida como “Cor personalizada”, e o aviso falado diz a ferramenta ligada ou que ela saiu")
    func accessibilityWording() {
        let custom = InkColor(red: 255, green: 128, blue: 0)
        #expect(InkSwatch(name: custom.displayHex, color: custom).accessibilityName == "Cor personalizada")
        #expect(InkPalette.swatches.map(\.accessibilityName) == InkPalette.swatches.map(\.name))
        #expect(InkWording.announcement(for: .draw(.pen)) == "Lápis ligado")
        #expect(InkWording.announcement(for: .draw(.highlighter)) == "Marca-texto ligado")
        #expect(InkWording.announcement(for: .erase) == "Apagador ligado")
        #expect(InkWording.announcement(for: nil) == "Ferramenta de desenho desligada")
    }

    // MARK: Cache de caminhos

    private static func stroke(x: Double, y: Double, tool: InkTool = .pen) -> InkStroke {
        InkStroke(
            points: [BoardPoint(x: x, y: y), BoardPoint(x: x + 40, y: y + 10), BoardPoint(x: x + 80, y: y)],
            width: tool.defaultWidth, color: .black, tool: tool
        ).normalized()
    }

    @Test("O cache devolve só os traços que cruzam a região, na ordem do mural, e cada camada só a parte que os traços dela ocupam")
    func renderCacheFiltersByRegion() throws {
        let cache = InkRenderCache()
        let near = Self.stroke(x: 100, y: 100)
        let far = Self.stroke(x: 5_000, y: 5_000)
        let behind = Self.stroke(x: -300, y: -200, tool: .highlighter)
        let ink = [behind, near, far]
        // A folga é a mesma do recorte dos cartões: 25 % da janela para cada lado.
        let region = try #require(InkRenderCache.region(around: CGRect(x: -100, y: -100, width: 600, height: 400)))
        #expect(region == CGRect(x: -250, y: -200, width: 900, height: 600))

        let visible = cache.visible(ink, in: region)
        #expect(visible.entries.map(\.stroke.id) == [behind.id, near.id], "a folga à esquerda e acima da origem também conta")
        #expect(visible.hasHighlighter && visible.hasOpaque)
        // O lápis vai de 100 a 180 (mais a largura e a folga da curva): a camada dele não cobre a região inteira.
        let opaque = try #require(visible.opaqueRect)
        #expect(opaque.minX >= 90 && opaque.maxX <= 190 && opaque.height < 40, "camada do lápis: \(opaque)")
        // O marca-texto passa da borda esquerda da região: a camada dele é cortada nela.
        let highlighter = try #require(visible.highlighterRect)
        #expect(highlighter.minX == region.minX, "camada do marca-texto: \(highlighter)")

        let more = ink + [Self.stroke(x: 200, y: 150)]
        let after = cache.visible(more, in: region)
        #expect(after.token != visible.token)
        #expect(after.entries.count == 3)
        #expect(InkRenderCache.region(around: .zero) == nil, "sem a janela medida não há região")
    }

    @Test("Só com lápis à vista não há camada de marca-texto, e vice-versa")
    func renderCacheCreatesOnlyTheLayersInView() throws {
        let cache = InkRenderCache()
        let region = try #require(InkRenderCache.region(around: CGRect(x: 0, y: 0, width: 800, height: 600)))
        let pens = cache.visible([Self.stroke(x: 100, y: 100), Self.stroke(x: 300, y: 300, tool: .marker)], in: region)
        #expect(pens.opaqueRect != nil && pens.highlighterRect == nil)
        let marks = cache.visible([Self.stroke(x: 100, y: 100, tool: .highlighter)], in: region)
        #expect(marks.opaqueRect == nil && marks.highlighterRect != nil)
        let none = cache.visible([Self.stroke(x: 9_000, y: 9_000)], in: region)
        #expect(none.entries.isEmpty && none.opaqueRect == nil && none.highlighterRect == nil)
    }

    @Test("Repetir a mesma tinta e a mesma região não refaz caminho nem percorre a tinta; só o traço novo ou trocado é refeito")
    func renderCacheRebuildsOnlyWhatChanged() throws {
        let cache = InkRenderCache()
        let first = Self.stroke(x: 100, y: 100)
        let second = Self.stroke(x: 300, y: 100)
        let region = try #require(InkRenderCache.region(around: CGRect(x: 0, y: 0, width: 800, height: 600)))

        let visible = cache.visible([first, second], in: region)
        #expect(cache.pathBuilds == 2 && cache.regionPasses == 1)
        let again = cache.visible([first, second], in: region)
        #expect(again.token == visible.token)
        #expect(cache.pathBuilds == 2 && cache.regionPasses == 1, "mesma tinta e mesma região: nada é refeito nem percorrido")

        // Outra região com a mesma tinta: percorre de novo, mas os caminhos ficam.
        _ = cache.visible([first, second], in: region.offsetBy(dx: 50, dy: 0))
        #expect(cache.pathBuilds == 2 && cache.regionPasses == 2)

        // Um traço novo: só ele vira caminho.
        let third = Self.stroke(x: 500, y: 100)
        _ = cache.visible([first, second, third], in: region)
        #expect(cache.pathBuilds == 3)

        // Mesmo id com outros pontos (importação, iCloud): o caminho daquele traço é refeito, e o desenho segue os pontos novos.
        var moved = second
        moved.points = [BoardPoint(x: 300, y: 400), BoardPoint(x: 380, y: 420)]
        let swapped = cache.visible([first, moved, third], in: region)
        #expect(cache.pathBuilds == 4, "só o traço trocado é refeito")
        let entry = try #require(swapped.entries.first { $0.stroke.id == second.id })
        #expect(entry.stroke.points == moved.points)
        #expect(entry.bounds.minY > 390, "a caixa é a dos pontos novos: \(entry.bounds)")
    }

    @Test("Sem tinta, o cache esquece todos os caminhos")
    func renderCacheEmptiesWithTheInk() throws {
        let cache = InkRenderCache()
        let region = try #require(InkRenderCache.region(around: CGRect(x: 0, y: 0, width: 800, height: 600)))
        let before = cache.visible([Self.stroke(x: 100, y: 100), Self.stroke(x: 300, y: 100)], in: region)
        #expect(cache.cachedPathCount == 2)
        cache.removeAll()
        #expect(cache.cachedPathCount == 0)
        let after = cache.visible([], in: region)
        #expect(after.entries.isEmpty && after.token != before.token)
    }

    @Test("O preto segue a aparência (branco no escuro); as outras cores não mudam; o marca-texto multiplica no claro e clareia no escuro")
    func styleFollowsTheAppearance() throws {
        func components(_ color: Color) throws -> [CGFloat] {
            let srgb = try #require(NSColor(color).usingColorSpace(.sRGB))
            return [srgb.redComponent, srgb.greenComponent, srgb.blueComponent]
        }
        func isClose(_ lhs: [CGFloat], _ rhs: [CGFloat]) -> Bool {
            zip(lhs, rhs).allSatisfy { abs($0 - $1) < 0.002 }
        }
        #expect(isClose(try components(InkStyle.color(.black, in: .light)), [0, 0, 0]))
        #expect(isClose(try components(InkStyle.color(.black, in: .dark)), [1, 1, 1]))
        let red = try #require(InkPalette.swatches.first { $0.name == "Vermelho" }).color
        #expect(isClose(try components(InkStyle.color(red, in: .dark)), try components(InkStyle.color(red, in: .light))))
        #expect(InkStyle.highlighterBlendMode(for: .light) == .multiply)
        #expect(InkStyle.highlighterBlendMode(for: .dark) == .normal)
    }

    @Test("Repetir a ferramenta que o fim do gesto desligou não gasta o lembrete; outra ferramenta ou desligar à mão gasta")
    func howToHintIgnoresRepeatAfterAutomaticOff() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let toolbox = InkToolbox(defaults: defaults)
        let key = InkHowToHint.defaultsKey

        toolbox.select(.pen)
        for _ in 0..<6 {
            toolbox.finishGesture(keepingTool: false)
            toolbox.select(.pen)
        }
        #expect(defaults.integer(forKey: key) == 1)

        toolbox.finishGesture(keepingTool: false)
        toolbox.select(.marker)
        #expect(defaults.integer(forKey: key) == 2)

        toolbox.finishGesture(keepingTool: false)
        toolbox.deactivate()
        toolbox.select(.marker)
        #expect(defaults.integer(forKey: key) == 3)
    }

    @Test("O lembrete de manter pressionado só conta quando uma ferramenta liga a partir de nenhuma, e para no limite")
    func howToHintCountsRealActivations() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let toolbox = InkToolbox(defaults: defaults)
        #expect(!toolbox.showsHowToHint)

        toolbox.select(.pen)
        #expect(toolbox.showsHowToHint)
        // Trocar de ferramenta, de forma ou para o apagador não é uma ativação nova.
        toolbox.select(.marker)
        toolbox.select(.rectangle)
        toolbox.selectEraser()
        #expect(defaults.integer(forKey: InkHowToHint.defaultsKey) == 1)

        for _ in 1..<InkHowToHint.limit {
            toolbox.deactivate()
            toolbox.select(.pen)
        }
        #expect(defaults.integer(forKey: InkHowToHint.defaultsKey) == InkHowToHint.limit)
        #expect(toolbox.showsHowToHint)

        toolbox.deactivate()
        toolbox.selectConnect()
        #expect(!toolbox.showsHowToHint)
        #expect(defaults.integer(forKey: InkHowToHint.defaultsKey) == InkHowToHint.limit)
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
