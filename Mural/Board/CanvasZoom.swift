import CoreGraphics
import Foundation
import MuralKit

/// Matemática do zoom do mural, separada da view para poder ser testada.
nonisolated enum CanvasZoom {
    static let range: ClosedRange<CGFloat> = 0.4...2.5
    /// Passo de Aproximar e Afastar (⌘= e ⌘−).
    static let step: CGFloat = 1.25
    /// Quanto o zoom ainda cede além dos limites durante a pinça (0 = trava, 1 = livre).
    static let resistance: CGFloat = 0.25
    /// Folga fixa, em pontos de tela, antes e depois dos cartões: é até onde o mural rola. Passa de meia janela em qualquer tela,
    /// para o centro dos cartões sempre alcançar o meio da janela, em qualquer zoom.
    static let slack: CGFloat = 4_096
    /// Onde o mural começa dentro da área rolável, depois da folga. Não muda com o zoom nem com a janela.
    static let origin = CGPoint(x: slack, y: slack)

    /// Área do mural: a folga, os cartões com sua margem e a folga de novo. Cresce quando o conteúdo cresce e não depende da
    /// janela, que só é medida depois do primeiro layout: a área já nasce pronta e a posição restaurada não para num limite provisório.
    struct Area: Equatable {
        /// Folga em pontos do mural, para dar `CanvasZoom.slack` na tela depois do zoom.
        let slack: CGFloat
        /// Da origem do mural até o fim da folga final, em pontos do mural.
        let content: CGSize
        /// Tamanho total na tela, já com o zoom.
        let layout: CGSize

        init(extent: CGSize, margin: CGFloat, zoom: CGFloat) {
            slack = CanvasZoom.slack / zoom
            content = CGSize(width: extent.width + margin + slack, height: extent.height + margin + slack)
            layout = CGSize(width: (content.width + slack) * zoom, height: (content.height + slack) * zoom)
        }
    }

    static func clamped(_ value: CGFloat) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Menor zoom permitido a quem usa o mural: o que ainda mostra todos os cartões na janela (com a margem de
    /// `fitting`), sem passar de 100 %. Assim um mural pequeno nunca fica preso numa visão ampliada demais, e um mural
    /// enorme mantém o piso absoluto de `range`. Sem cartões ou sem janela medida, vale o piso absoluto.
    static func minimumZoom(geometry: ContentGeometry?, viewport: CGSize) -> CGFloat {
        guard let geometry, viewport.width > 0, viewport.height > 0 else { return range.lowerBound }
        return clamped(min(1, geometry.fitting(in: viewport)))
    }

    /// Zoom durante a pinça: livre dentro dos limites; fora deles, resiste como um
    /// elástico em vez de parar seco. Ao soltar, assenta no limite.
    static func rubberBanded(_ value: CGFloat, lowerBound: CGFloat = range.lowerBound) -> CGFloat {
        if value > range.upperBound {
            return range.upperBound * pow(value / range.upperBound, resistance)
        }
        if value < lowerBound {
            return lowerBound * pow(value / lowerBound, resistance)
        }
        return value
    }

    /// Rolagem que mantém parado na tela o ponto `anchor` quando o zoom é multiplicado
    /// por `scale`. `anchor` está em coordenadas do conteúdo ampliado (rolagem + posição
    /// na janela); o conteúdo cresce a partir do canto superior esquerdo.
    static func offset(keeping anchor: CGPoint, from offset: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: offset.x + anchor.x * (scale - 1), y: offset.y + anchor.y * (scale - 1))
    }

    /// O que a janela mostra durante a escala visual da pinça e do assentamento, em coordenadas do conteúdo no zoom confirmado.
    /// A escala é ancorada em `anchor` e seguida do deslocamento, como no canvas: um ponto P aparece em A + s·(P − A) + t, então a
    /// área `visible` da janela mostra os pontos A + (V − A − t)/s. Sem pinça (escala 1, sem deslocamento) é a própria `visible`.
    static func liveVisibleRect(_ visible: CGRect, anchor: CGPoint, scale: CGFloat, translation: CGSize) -> CGRect {
        guard scale > 0, scale.isFinite, scale != 1 || translation != .zero else { return visible }
        return CGRect(
            x: anchor.x + (visible.minX - anchor.x - translation.width) / scale,
            y: anchor.y + (visible.minY - anchor.y - translation.height) / scale,
            width: visible.width / scale, height: visible.height / scale)
    }

    /// Zoom que faz caber na janela a área ocupada pelos cartões, com uma margem.
    static func fitting(extent: CGSize, in viewport: CGSize, margin: CGFloat = 80) -> CGFloat {
        guard viewport.width > 0, viewport.height > 0 else { return 1 }
        let width = max(extent.width + margin, 1)
        let height = max(extent.height + margin, 1)
        return clamped(min(viewport.width / width, viewport.height / height))
    }
    /// O mural solto inteiro: os cartões, os textos livres e a tinta (a caixa de todos os traços conta como um elemento).
    @MainActor
    static func geometry(of model: BoardModel) -> ContentGeometry? {
        let frames = model.board.diagrams.compactMap { $0.bounds }.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        return geometry(items: model.rootItems, freeTexts: model.freeTexts, inkBounds: model.inkBounds, diagramFrames: frames)
    }

    /// - Parameter inkBounds: a caixa da tinta (`InkGeometry.boundingRect(of:)`); sem ela, “Ajustar à Janela” e a abertura do
    ///   mural deixariam de fora um desenho longe dos cartões.
    static func geometry(items: [BoardItem], freeTexts: [BoardFreeText], inkBounds: BoardRect? = nil, diagramFrames: [CGRect] = [])
        -> ContentGeometry?
    {
        let ink = inkBounds.map { [CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)] } ?? []
        let frames =
            items.map { item in
                let size = BoardLayout.size(of: item)
                return CGRect(x: item.position.x, y: item.position.y, width: size.width, height: size.height)
            }
            + freeTexts.map { text in
                let size = BoardLayout.size(of: text)
                return CGRect(x: text.position.x, y: text.position.y, width: size.width, height: size.height)
            }
            + ink + diagramFrames
        return ContentGeometry(frames: frames)
    }

    /// Centro médio dos elementos e seus limites, em pontos lógicos do mural.
    struct ContentGeometry: Equatable {
        let center: CGPoint
        let bounds: CGRect

        init?(frames: [CGRect]) {
            guard !frames.isEmpty else { return nil }
            var bounds = CGRect.null
            var x: CGFloat = 0
            var y: CGFloat = 0
            for frame in frames {
                bounds = bounds.union(frame)
                x += frame.midX
                y += frame.midY
            }
            center = CGPoint(x: x / CGFloat(frames.count), y: y / CGFloat(frames.count))
            self.bounds = bounds
        }

        func fitting(in viewport: CGSize, margin: CGFloat = 80) -> CGFloat {
            let width = 2 * max(center.x - bounds.minX, bounds.maxX - center.x) + margin
            let height = 2 * max(center.y - bounds.minY, bounds.maxY - center.y) + margin
            return CanvasZoom.fitting(extent: CGSize(width: width, height: height), in: viewport, margin: 0)
        }

        /// Se a janela centrada em `center` alcança a área dos cartões. Janela ainda sem medida conta como alcançada.
        func isInView(center: CGPoint, viewport: CGSize, zoom: CGFloat) -> Bool {
            guard viewport.width > 0, viewport.height > 0, zoom > 0 else { return true }
            let size = CGSize(width: viewport.width / zoom, height: viewport.height / zoom)
            let visible = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            return visible.intersects(bounds)
        }
    }

}
