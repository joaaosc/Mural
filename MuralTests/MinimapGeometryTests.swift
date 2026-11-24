import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Geometria do minimapa")
struct MinimapGeometryTests {
    private let frame = CGSize(width: 200, height: 130)

    private func close(_ lhs: CGFloat, _ rhs: CGFloat, tolerance: CGFloat = 1e-6) -> Bool {
        abs(lhs - rhs) <= tolerance
    }

    private func close(_ lhs: CGPoint, _ rhs: CGPoint, tolerance: CGFloat = 1e-6) -> Bool {
        close(lhs.x, rhs.x, tolerance: tolerance) && close(lhs.y, rhs.y, tolerance: tolerance)
    }

    // MARK: Escala e conversão

    @Test("O conteúdo cabe no minimapa, centralizado, e a conversão de ida e volta devolve o mesmo ponto")
    func fitsCenteredAndRoundTrips() throws {
        let content = CGRect(x: 100, y: 50, width: 1_000, height: 500)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))

        // 188 pt de largura útil para 1 000 pt de mural: a largura manda; a altura sobra e fica centralizada.
        #expect(close(geometry.scale, 0.188))
        #expect(close(geometry.box.width, 188))
        #expect(close(geometry.box.height, 94))
        #expect(close(geometry.box.minX, 6))
        #expect(close(geometry.box.minY, 18))
        #expect(close(geometry.point(forMural: CGPoint(x: 100, y: 50)), CGPoint(x: 6, y: 18)))

        let point = CGPoint(x: 640, y: 310)
        #expect(close(geometry.muralPoint(forMinimap: geometry.point(forMural: point)), point))
    }

    @Test("Com a janela para além dos cartões, a caixa e a escala não mudam e o indicador é recortado")
    func visibleAreaOutsideContentKeepsTheBox() throws {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 500)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))

        // A janela cobre a metade esquerda do conteúdo e mais 500 pt de vazio à esquerda.
        let visible = CGRect(x: -500, y: 0, width: 1_000, height: 500)
        let indicator = geometry.indicatorRect(forVisible: visible)
        #expect(geometry.box.contains(indicator))
        #expect(close(indicator.minX, geometry.box.minX))
        #expect(close(indicator.width, 500 * geometry.scale))
        #expect(close(indicator.height, 500 * geometry.scale))
        // A caixa é a mesma de antes de rolar: a escala só depende do conteúdo.
        #expect(close(geometry.scale, 0.188))
    }

    @Test("Com a janela toda fora do conteúdo, o indicador vira uma tira fina na borda mais próxima")
    func indicatorOutsideTheContentBecomesAStrip() throws {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 500)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))
        let thickness = MinimapGeometry.outsideStripThickness
        let side = MinimapGeometry.minimumIndicatorSide

        let left = geometry.indicatorRect(forVisible: CGRect(x: -3_000, y: 100, width: 800, height: 300))
        #expect(close(left.minX, geometry.box.minX) && close(left.width, thickness) && left.height >= side)
        #expect(geometry.box.contains(left))

        let right = geometry.indicatorRect(forVisible: CGRect(x: 5_000, y: 100, width: 800, height: 300))
        #expect(close(right.maxX, geometry.box.maxX) && close(right.width, thickness))

        let above = geometry.indicatorRect(forVisible: CGRect(x: 100, y: -4_000, width: 800, height: 300))
        #expect(close(above.minY, geometry.box.minY) && close(above.height, thickness) && above.width >= side)

        let below = geometry.indicatorRect(forVisible: CGRect(x: 100, y: 9_000, width: 800, height: 300))
        #expect(close(below.maxY, geometry.box.maxY) && close(below.height, thickness))
        #expect(geometry.box.contains(above) && geometry.box.contains(below) && geometry.box.contains(right))
    }

    @Test("Sem nada finito para mostrar não há geometria")
    func invalidInputsGiveNoGeometry() {
        #expect(MinimapGeometry(content: nil, size: frame) == nil)
        #expect(MinimapGeometry(content: .null, size: frame) == nil)
        #expect(MinimapGeometry(content: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), size: frame) == nil)
        #expect(MinimapGeometry(content: CGRect(x: 0, y: 0, width: 10, height: 10), size: .zero) == nil)
    }

    @Test("Um clique no mapa leva ao ponto certo mesmo com a janela fora do conteúdo")
    func clickMapsToTheRightPointWhateverTheWindow() throws {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 500)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))
        let target = CGPoint(x: 250, y: 125)
        #expect(close(geometry.muralPoint(forMinimap: geometry.point(forMural: target)), target))
    }

    @Test("Um clique fora da caixa vale o ponto mais próximo dela")
    func pointsOutsideTheBoxAreClamped() throws {
        let content = CGRect(x: 100, y: 50, width: 1_000, height: 500)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))

        #expect(close(geometry.muralPoint(forMinimap: CGPoint(x: -40, y: -40)), CGPoint(x: 100, y: 50)))
        #expect(close(geometry.muralPoint(forMinimap: CGPoint(x: 900, y: 900)), CGPoint(x: 1_100, y: 550)))
    }

    @Test("O retângulo da janela nunca fica menor que o mínimo e mantém o centro")
    func indicatorKeepsAMinimumSide() throws {
        let content = CGRect(x: 0, y: 0, width: 100_000, height: 60_000)
        let geometry = try #require(MinimapGeometry(content: content, size: frame))
        let visible = CGRect(x: 500, y: 700, width: 800, height: 600)

        let indicator = geometry.indicatorRect(forVisible: visible)
        #expect(close(indicator.width, MinimapGeometry.minimumIndicatorSide))
        #expect(close(indicator.height, MinimapGeometry.minimumIndicatorSide))
        #expect(close(CGPoint(x: indicator.midX, y: indicator.midY), geometry.point(forMural: CGPoint(x: 900, y: 1_000))))
    }

    // MARK: Tamanho do minimapa

    @Test("O minimapa segue a proporção do conteúdo dentro do teto, sem ficar fino demais")
    func frameSizeFollowsTheContent() {
        func size(_ width: CGFloat, _ height: CGFloat) -> CGSize {
            MinimapGeometry.frameSize(forContent: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func expect(_ actual: CGSize, _ width: CGFloat, _ height: CGFloat, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(
                close(actual.width, width, tolerance: 1e-6) && close(actual.height, height, tolerance: 1e-6), sourceLocation: sourceLocation
            )
        }
        #expect(MinimapGeometry.frameSize(forContent: nil) == MinimapGeometry.maximumSize)
        expect(size(1_000, 1_000), 130, 130)
        expect(size(2_000, 1_000), 200, 100)
        // Comprido demais: a altura de 5 pt seria impossível de clicar.
        expect(size(20_000, 500), 200, 64)
        expect(size(500, 20_000), 64, 130)
    }

    // MARK: Rolagem

    /// A geometria de uma janela útil `viewport`, sem recuos e com a área rolável `contentSize` (zero: sem medida, sem teto).
    private func metrics(_ viewport: CGSize, contentSize: CGSize = .zero) -> CanvasScrollMetrics {
        CanvasScrollMetrics(contentOffset: .zero, containerSize: viewport, contentSize: contentSize)
    }

    @Test("A rolagem que centraliza um ponto é a conta do Ajustar à Janela")
    func scrollTargetUsesTheFitFormula() {
        let origin = CanvasZoom.origin
        let target = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: 500, y: 300), zoom: 0.5, origin: origin, in: metrics(CGSize(width: 800, height: 600)))
        #expect(close(target, CGPoint(x: origin.x + 250 - 400, y: origin.y + 150 - 300)))
    }

    @Test("A rolagem calculada reabre com a janela centrada no mesmo ponto que a restauração grava")
    @MainActor
    func scrollTargetRoundTripsWithTheWorkspaceCenter() {
        let center = CGPoint(x: 1_234, y: -321)
        let geometry = metrics(CGSize(width: 1_000, height: 700))
        let target = CanvasWorkspaceMath.targetOffset(centering: center, zoom: 1.25, origin: CanvasZoom.origin, in: geometry)
        let restored = CanvasWorkspaceMath.logicalCenter(of: geometry.scrolled(to: target), zoom: 1.25, origin: CanvasZoom.origin)
        #expect(close(restored, center))
    }

    @Test("A rolagem não passa do que o mural consegue rolar")
    func scrollTargetIsClampedToTheContent() {
        let content = CGSize(width: 4_000, height: 3_000)
        let geometry = metrics(CGSize(width: 800, height: 600), contentSize: content)
        let far = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: 90_000, y: 90_000), zoom: 1, origin: CanvasZoom.origin, in: geometry)
        #expect(close(far, CGPoint(x: 3_200, y: 2_400)))

        let before = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: -90_000, y: -90_000), zoom: 1, origin: CanvasZoom.origin, in: geometry)
        #expect(close(before, .zero))

        // Janela maior que a área rolável: só resta o começo.
        let small = CanvasWorkspaceMath.targetOffset(
            centering: .zero, zoom: 1, in: metrics(CGSize(width: 5_000, height: 5_000), contentSize: content))
        #expect(close(small, .zero))
    }

    // MARK: Quando aparece

    @Test("O minimapa aparece quando algum conteúdo está fora da área visível e some quando tudo está à vista")
    func needsMinimapWhenContentIsOutsideTheVisibleArea() {
        let visible = CGRect(x: 0, y: 0, width: 1_200, height: 800)
        // Conteúdo pequeno, todo à vista: some.
        #expect(!MinimapGeometry.needsMinimap(content: CGRect(x: 100, y: 100, width: 400, height: 300), visible: visible, wasShown: false))
        // Conteúdo pequeno, mas rolado para fora da vista (cabia na janela): aparece.
        #expect(MinimapGeometry.needsMinimap(content: CGRect(x: 2_000, y: 100, width: 400, height: 300), visible: visible, wasShown: false))
        // Parte para fora, parte à vista.
        #expect(MinimapGeometry.needsMinimap(content: CGRect(x: 1_000, y: 100, width: 400, height: 300), visible: visible, wasShown: false))
        // Conteúdo maior que a janela, mesmo centrado.
        #expect(MinimapGeometry.needsMinimap(content: CGRect(x: -50, y: -50, width: 1_300, height: 900), visible: visible, wasShown: false))
        // Área ainda sem medida ou sem conteúdo: escondido.
        #expect(!MinimapGeometry.needsMinimap(content: nil, visible: visible, wasShown: false))
        #expect(!MinimapGeometry.needsMinimap(content: CGRect(x: 0, y: 0, width: 10, height: 10), visible: .zero, wasShown: false))
    }

    @Test("Na borda a decisão tem histerese: não pisca por poucos pontos")
    func needsMinimapHasHysteresis() {
        let visible = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        let slightlyOut = CGRect(x: 100, y: 100, width: 902, height: 300)  // passa 2 pt da borda direita
        #expect(!MinimapGeometry.needsMinimap(content: slightlyOut, visible: visible, wasShown: false))
        #expect(MinimapGeometry.needsMinimap(content: slightlyOut, visible: visible, wasShown: true))
        let clearlyOut = CGRect(x: 100, y: 100, width: 910, height: 300)  // passa 10 pt
        #expect(MinimapGeometry.needsMinimap(content: clearlyOut, visible: visible, wasShown: false))
    }

    @Test("A fração visível é a área do conteúdo que cabe na janela")
    func visibleFractionMeasuresTheOverlap() {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 1_000)
        #expect(
            close(CGFloat(MinimapGeometry.visibleFraction(visible: CGRect(x: 0, y: 0, width: 500, height: 1_000), content: content)), 0.5))
        #expect(MinimapGeometry.visibleFraction(visible: CGRect(x: -100, y: -100, width: 2_000, height: 2_000), content: content) == 1)
        #expect(MinimapGeometry.visibleFraction(visible: CGRect(x: 5_000, y: 5_000, width: 100, height: 100), content: content) == 0)
        // Conteúdo sem área (um traço reto): vale tocar ou não.
        let line = CGRect(x: 0, y: 0, width: 400, height: 0)
        #expect(MinimapGeometry.visibleFraction(visible: CGRect(x: 100, y: -50, width: 100, height: 100), content: line) == 1)
        #expect(MinimapGeometry.visibleFraction(visible: CGRect(x: 100, y: 500, width: 100, height: 100), content: line) == 0)
    }
}

@Suite("Conteúdo do minimapa")
struct MinimapContentTests {
    private func item(_ kind: ItemKind, x: Double = 0, y: Double = 0, sticky: StickyColor? = nil, tag: TagColor? = nil) -> BoardItem {
        var item = BoardItem(kind: kind, title: "Item", position: BoardPoint(x: x, y: y))
        item.stickyColor = sticky
        item.colorTag = tag
        return item
    }

    @Test("Cada tipo de cartão tem o estilo combinado")
    func styleByKind() {
        #expect(MinimapCardStyle(item(.image)) == .media)
        #expect(MinimapCardStyle(item(.video)) == .media)
        #expect(MinimapCardStyle(item(.text)) == .paper)
        #expect(MinimapCardStyle(item(.checklist)) == .paper)
        #expect(MinimapCardStyle(item(.sticky, sticky: .blue)) == .sticky(.blue))
        // Post-it sem cor gravada é amarelo, como no mural.
        #expect(MinimapCardStyle(item(.sticky)) == .sticky(.yellow))
        #expect(MinimapCardStyle(item(.folder, tag: .green)) == .folder(.green))
        #expect(MinimapCardStyle(item(.folder)) == .folder(nil))
        for kind in [ItemKind.link, .music, .contact, .reminder, .pdf] {
            #expect(MinimapCardStyle(item(kind)) == .neutral)
        }
    }

    @Test("Os retângulos saem agrupados por estilo, de baixo para cima, e a caixa une tudo")
    func groupsAndBounds() throws {
        let items = [
            item(.sticky, x: 0, y: 0, sticky: .pink),
            item(.image, x: 400, y: 300),
            item(.text, x: 900, y: 100),
            item(.image, x: 100, y: 700),
        ]
        let text = BoardFreeText(text: "Livre", position: BoardPoint(x: -300, y: 50))
        let stroke = InkStroke(
            points: [BoardPoint(x: 2_000, y: 2_000), BoardPoint(x: 2_100, y: 2_050)], width: 2,
            color: InkColor(red: 0, green: 0, blue: 0), tool: .pen)
        let ink = try #require(MinimapInkLine(stroke))
        let content = MinimapContent(revision: 7, items: items, freeTexts: [text], ink: [ink])

        #expect(content.revision == 7)
        #expect(content.count == 5, "a tinta não vira retângulo")
        #expect(content.inkGroups.count == 1)
        #expect(content.groups.map(\.style) == [.media, .paper, .neutral, .sticky(.pink)])
        #expect(content.groups.first { $0.style == .media }?.frames.count == 2)
        let bounds = try #require(content.bounds)
        #expect(bounds.minX == -300)
        #expect(bounds.maxX == 2_101, "a caixa do traço inclui metade da largura")
        #expect(bounds.maxY == 2_051)
        // A ordem não depende do dicionário: duas montagens dão o mesmo resultado.
        #expect(content == MinimapContent(revision: 7, items: items, freeTexts: [text], ink: [ink]))
    }

    @Test("O minimapa inclui os limites dos nós de diagramas")
    func diagramFramesContributeToBounds() throws {
        let frame = CGRect(x: 400, y: 250, width: 120, height: 80)
        let content = MinimapContent(items: [], diagramFrames: [frame])
        #expect(content.bounds == frame)
        #expect(content.groups.first?.frames == [frame])
    }

    @Test("Os traços se agrupam por cor e ferramenta, com o marca-texto por baixo, e a linha é simplificada")
    func inkGroupsByColorAndSimplifies() throws {
        let black = InkColor(red: 0, green: 0, blue: 0)
        let yellow = InkColor(red: 255, green: 230, blue: 0, alpha: 255)
        // Cem pontos quase em linha reta: cabem em poucos pontos com a tolerância fixa.
        let straight = (0..<100).map { BoardPoint(x: Double($0) * 5, y: Double($0 % 2) * 0.5) }
        let pen = InkStroke(points: straight, width: 2, color: black, tool: .pen)
        let marker = InkStroke(points: straight, width: 4, color: black, tool: .marker)
        let highlighter = InkStroke(points: straight, width: 20, color: yellow, tool: .highlighter)
        let lines = [pen, marker, highlighter].compactMap(MinimapInkLine.init)
        let content = MinimapContent(items: [], ink: lines)

        #expect(content.inkGroups.count == 2)
        #expect(content.inkGroups[0].isHighlighter && content.inkGroups[0].color == yellow)
        #expect(content.inkGroups[1].lines.count == 2, "caneta e marcador da mesma cor dividem um caminho")
        #expect(lines[0].points.count < 10)
        #expect(lines[0].pointCount == 100)
        #expect(content.count == 0)
        let bounds = try #require(content.bounds)
        #expect(bounds.width >= 495 && bounds.height >= 20, "o mapa alcança o desenho, com a largura do traço")
    }

    @Test("Traço sem pontos não vira linha")
    func emptyStrokeIsDropped() {
        let stroke = InkStroke(points: [], width: 2, color: InkColor(red: 0, green: 0, blue: 0), tool: .pen)
        #expect(MinimapInkLine(stroke) == nil)
    }

    @Test("Posição que não é número não vira retângulo nem estraga a caixa")
    func nonFiniteFramesAreDropped() throws {
        let items = [
            item(.text, x: 10, y: 10),
            item(.text, x: .nan, y: 10),
            item(.text, x: 10, y: .infinity),
        ]
        let content = MinimapContent(items: items)
        #expect(content.count == 1)
        let bounds = try #require(content.bounds)
        #expect(bounds.origin.x.isFinite && bounds.origin.y.isFinite && bounds.width.isFinite && bounds.height.isFinite)
    }

    @Test("Mural vazio não tem caixa")
    func emptyBoardHasNoBounds() {
        let content = MinimapContent(items: [])
        #expect(content.bounds == nil)
        #expect(content.groups.isEmpty)
    }
}
