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

    @Test("Com a janela para além dos cartões, a caixa cresce e os dois continuam dentro do minimapa")
    func visibleAreaOutsideContentGrowsTheBox() throws {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 500)
        let visible = CGRect(x: -2_000, y: 0, width: 1_000, height: 500)
        let withWindow = try #require(MinimapGeometry(content: content, visible: visible, size: frame))
        let contentOnly = try #require(MinimapGeometry(content: content, size: frame))

        #expect(withWindow.scale < contentOnly.scale)
        let bounds = CGRect(origin: .zero, size: frame)
        #expect(bounds.contains(withWindow.rect(forMural: content)))
        #expect(bounds.contains(withWindow.indicatorRect(forVisible: visible)))
    }

    @Test("Sem nada finito para mostrar não há geometria")
    func invalidInputsGiveNoGeometry() {
        #expect(MinimapGeometry(content: nil, size: frame) == nil)
        #expect(MinimapGeometry(content: .null, visible: .zero, size: frame) == nil)
        #expect(MinimapGeometry(content: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), size: frame) == nil)
        #expect(MinimapGeometry(content: CGRect(x: 0, y: 0, width: 10, height: 10), size: .zero) == nil)
    }

    @Test("Uma área visível vazia não puxa a caixa para a origem")
    func emptyVisibleAreaIsIgnored() throws {
        let content = CGRect(x: 5_000, y: 5_000, width: 400, height: 300)
        let geometry = try #require(MinimapGeometry(content: content, visible: .zero, size: frame))
        let reference = try #require(MinimapGeometry(content: content, size: frame))
        #expect(geometry == reference)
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

    @Test("A rolagem que centraliza um ponto é a conta do Ajustar à Janela")
    func scrollTargetUsesTheFitFormula() {
        let origin = CanvasZoom.origin
        let target = MinimapGeometry.scrollTarget(
            center: CGPoint(x: 500, y: 300), zoom: 0.5, viewport: CGSize(width: 800, height: 600), origin: origin)
        #expect(close(target, CGPoint(x: origin.x + 250 - 400, y: origin.y + 150 - 300)))
    }

    @Test("A rolagem calculada reabre com a janela centrada no mesmo ponto que a restauração grava")
    @MainActor
    func scrollTargetRoundTripsWithTheWorkspaceCenter() {
        let center = CGPoint(x: 1_234, y: -321)
        let viewport = CGSize(width: 1_000, height: 700)
        let target = MinimapGeometry.scrollTarget(center: center, zoom: 1.25, viewport: viewport, origin: CanvasZoom.origin)
        let restored = CanvasWorkspaceMath.logicalCenter(
            visibleRect: CGRect(origin: target, size: viewport), zoom: 1.25, origin: CanvasZoom.origin)
        #expect(close(restored, center))
    }

    @Test("A rolagem não passa do que o mural consegue rolar")
    func scrollTargetIsClampedToTheContent() {
        let viewport = CGSize(width: 800, height: 600)
        let content = CGSize(width: 4_000, height: 3_000)
        let far = MinimapGeometry.scrollTarget(
            center: CGPoint(x: 90_000, y: 90_000), zoom: 1, viewport: viewport, origin: CanvasZoom.origin, contentSize: content)
        #expect(close(far, CGPoint(x: 3_200, y: 2_400)))

        let before = MinimapGeometry.scrollTarget(
            center: CGPoint(x: -90_000, y: -90_000), zoom: 1, viewport: viewport, origin: CanvasZoom.origin, contentSize: content)
        #expect(close(before, .zero))

        // Janela maior que a área rolável: só resta o começo.
        let small = MinimapGeometry.scrollTarget(
            center: .zero, zoom: 1, viewport: CGSize(width: 5_000, height: 5_000), origin: .zero, contentSize: content)
        #expect(close(small, .zero))
    }

    // MARK: Quando aparece

    @Test("O minimapa só tem o que mostrar quando o mural passa da janela")
    func exceedsWindowOnlyWhenContentOverflows() {
        let content = CGRect(x: 0, y: 0, width: 1_000, height: 500)
        let viewport = CGSize(width: 1_200, height: 800)
        #expect(!MinimapGeometry.exceedsWindow(content: content, zoom: 1, viewport: viewport))
        #expect(MinimapGeometry.exceedsWindow(content: content, zoom: 2, viewport: viewport))
        // Só a altura passa.
        #expect(MinimapGeometry.exceedsWindow(content: content, zoom: 1, viewport: CGSize(width: 1_200, height: 400)))
        // Cabe com exatidão: nada a navegar.
        #expect(!MinimapGeometry.exceedsWindow(content: content, zoom: 1, viewport: CGSize(width: 1_000, height: 500)))
        // Sem conteúdo, sem janela medida ou sem zoom: escondido.
        #expect(!MinimapGeometry.exceedsWindow(content: nil, zoom: 2, viewport: viewport))
        #expect(!MinimapGeometry.exceedsWindow(content: content, zoom: 2, viewport: .zero))
        #expect(!MinimapGeometry.exceedsWindow(content: content, zoom: 0, viewport: viewport))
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
        let ink = BoardRect(x: 2_000, y: 2_000, width: 100, height: 50)
        let content = MinimapContent(revision: 7, items: items, freeTexts: [text], inkBounds: ink)

        #expect(content.revision == 7)
        #expect(content.count == 6)
        #expect(content.groups.map(\.style) == [.ink, .media, .paper, .neutral, .sticky(.pink)])
        #expect(content.groups.first { $0.style == .media }?.frames.count == 2)
        let bounds = try #require(content.bounds)
        #expect(bounds.minX == -300)
        #expect(bounds.maxX == 2_100)
        #expect(bounds.maxY == 2_050)
        // A ordem não depende do dicionário: duas montagens dão o mesmo resultado.
        #expect(content == MinimapContent(revision: 7, items: items, freeTexts: [text], inkBounds: ink))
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
