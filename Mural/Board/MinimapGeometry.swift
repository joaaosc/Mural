import CoreGraphics
import Foundation
import MuralKit

/// Como um elemento do mural é pintado no minimapa. A cor mora na view; aqui fica só a classificação, que não depende de
/// SwiftUI e por isso se testa sozinha.
nonisolated enum MinimapCardStyle: Hashable, Sendable {
    /// Foto e vídeo: cinza médio.
    case media
    /// Nota de texto e lista: a cor do papel.
    case paper
    /// Post-it: a própria cor.
    case sticky(StickyColor)
    /// Pasta, tingida pela cor da tag quando tem uma.
    case folder(TagColor?)
    /// Link, música, contato, lembrete, PDF e textos livres.
    case neutral

    init(_ item: BoardItem) {
        switch item.kind {
        case .image, .video: self = .media
        case .text, .checklist: self = .paper
        case .sticky: self = .sticky(item.stickyColor ?? .yellow)
        case .folder: self = .folder(item.colorTag)
        case .pdf, .link, .reminder, .music, .contact, .audio, .fileReference, .appLink: self = .neutral
        }
    }

    /// Posição na pilha de desenho (os de baixo primeiro) e um desempate fixo dentro dela. Sem o desempate, a ordem dos grupos
    /// dependeria da ordem do dicionário, que muda a cada execução.
    fileprivate var drawOrder: (Int, String) {
        switch self {
        case .media: (0, "")
        case .paper: (1, "")
        case .neutral: (2, "")
        case .folder(let tag): (3, tag?.rawValue ?? "")
        case .sticky(let color): (4, color.rawValue)
        }
    }
}

/// Um traço de tinta pronto para o minimapa: a linha central simplificada (poucos pontos bastam numa miniatura) e a caixa do
/// traço inteiro. Um traço não muda depois de criado, então quem guarda isto pode reaproveitar enquanto o id e a quantidade
/// de pontos forem os mesmos.
nonisolated struct MinimapInkLine: Equatable, Sendable {
    /// Quanto a linha pode se afastar do traço, em pontos do mural. Fixa: a miniatura nunca mostra o traço de perto.
    static let tolerance = 6.0

    let id: UUID
    /// Quantos pontos o traço tinha antes de simplificar: a segunda parte da chave de reaproveitamento.
    let pointCount: Int
    let color: InkColor
    let isHighlighter: Bool
    let points: [CGPoint]
    /// A caixa do traço com a largura dele, em pontos do mural.
    let bounds: CGRect

    /// `nil` para um traço sem pontos ou com coordenada que não é número (arquivo adulterado).
    init?(_ stroke: InkStroke) {
        guard let box = InkGeometry.boundingRect(of: stroke) else { return nil }
        let rect = CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
        guard rect.isFinite, rect.width > 0, rect.height > 0 else { return nil }
        id = stroke.id
        pointCount = stroke.points.count
        color = stroke.color
        isHighlighter = stroke.tool == .highlighter
        points = InkGeometry.simplified(stroke.points, tolerance: Self.tolerance).map { CGPoint(x: $0.x, y: $0.y) }
        bounds = rect
    }
}

/// O que o minimapa desenha de um mural: um retângulo por cartão da raiz e por texto livre, agrupados por estilo (cada grupo vira
/// um só caminho e uma só pintura, em vez de um desenho por cartão), mais os traços de tinta como linhas finas agrupadas por
/// cor. Tudo em pontos do mural.
nonisolated struct MinimapContent: Equatable, Sendable {
    struct StyleGroup: Equatable, Sendable {
        let style: MinimapCardStyle
        let frames: [CGRect]
    }

    /// Traços de uma mesma cor e ferramenta (marca-texto ou não), que viram um só caminho.
    struct InkGroup: Equatable, Sendable {
        let color: InkColor
        let isHighlighter: Bool
        let lines: [[CGPoint]]
    }

    /// De qual revisão do mural isto saiu (`BoardModel.boardRevision`). As views comparam por ela, não pelos retângulos.
    let revision: UInt64
    /// Do que fica embaixo para o que fica em cima.
    let groups: [StyleGroup]
    /// A tinta, do que fica embaixo para o que fica em cima: o marca-texto primeiro, como no mural.
    let inkGroups: [InkGroup]
    /// A união de tudo o que foi desenhado; `nil` num mural vazio.
    let bounds: CGRect?

    /// - Parameters:
    ///   - itemSizes: os tamanhos já calculados dos cartões (`BoardModel.rootItemSizes`); quem faltar é medido na hora.
    ///   - ink: os traços já preparados (`MinimapInkLine`); a caixa deles entra na do mapa.
    init(
        revision: UInt64 = 0,
        items: [BoardItem],
        itemSizes: [UUID: BoardSize] = [:],
        freeTexts: [BoardFreeText] = [],
        freeTextSizes: [UUID: BoardSize] = [:],
        ink: [MinimapInkLine] = []
    ) {
        var framesByStyle: [MinimapCardStyle: [CGRect]] = [:]
        var bounds = CGRect.null

        func add(_ frame: CGRect, as style: MinimapCardStyle) {
            // Posição ou tamanho que não é número (arquivo adulterado) ou sem área não vira desenho: um `NaN` aqui estragaria a
            // escala de todo o minimapa.
            guard Self.isDrawable(frame) else { return }
            framesByStyle[style, default: []].append(frame)
            bounds = bounds.union(frame)
        }

        for item in items {
            let size = itemSizes[item.id].map { ($0.width, $0.height) } ?? BoardLayout.size(of: item)
            add(
                CGRect(x: item.position.x, y: item.position.y, width: size.0, height: size.1),
                as: MinimapCardStyle(item))
        }
        for text in freeTexts {
            let size = freeTextSizes[text.id].map { ($0.width, $0.height) } ?? BoardLayout.size(of: text)
            add(CGRect(x: text.position.x, y: text.position.y, width: size.0, height: size.1), as: .neutral)
        }
        struct InkKey: Hashable {
            let color: InkColor
            let isHighlighter: Bool
        }
        var linesByKey: [InkKey: [[CGPoint]]] = [:]
        for line in ink where Self.isDrawable(line.bounds) {
            linesByKey[InkKey(color: line.color, isHighlighter: line.isHighlighter), default: []].append(line.points)
            bounds = bounds.union(line.bounds)
        }

        self.revision = revision
        groups = framesByStyle.map { StyleGroup(style: $0.key, frames: $0.value) }
            .sorted { $0.style.drawOrder < $1.style.drawOrder }
        // Ordem fixa (marca-texto antes, depois pela cor), senão dependeria do dicionário.
        inkGroups = linesByKey.map { InkGroup(color: $0.key.color, isHighlighter: $0.key.isHighlighter, lines: $0.value) }
            .sorted {
                if $0.isHighlighter != $1.isHighlighter { return $0.isHighlighter }
                return ($0.color.red, $0.color.green, $0.color.blue, $0.color.alpha)
                    < ($1.color.red, $1.color.green, $1.color.blue, $1.color.alpha)
            }
        self.bounds = bounds.isNull ? nil : bounds
    }

    /// Quantos retângulos o minimapa desenha.
    var count: Int { groups.reduce(0) { $0 + $1.frames.count } }

    private static func isDrawable(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite && frame.origin.y.isFinite && frame.width.isFinite && frame.height.isFinite
            && frame.width > 0 && frame.height > 0
    }
}

/// A conta entre o mural e o minimapa, sem SwiftUI: escala, deslocamento, conversão nos dois sentidos e a rolagem que leva a
/// janela a um ponto clicado.
///
/// A caixa que cabe no minimapa é só o conteúdo: rolar para o vazio não muda a escala nem o tamanho do mapa. O retângulo da
/// janela é recortado na caixa; fora dela, vira uma tira fina na borda mais próxima (`indicatorRect(forVisible:)`).
nonisolated struct MinimapGeometry: Equatable, Sendable {
    /// O maior tamanho do minimapa, em pontos da tela.
    static let maximumSize = CGSize(width: 200, height: 130)
    /// Folga entre a caixa e a borda do minimapa, em pontos da tela.
    static let margin: CGFloat = 6
    /// O menor lado do retângulo da janela: num mural enorme ele encolheria a um pingo que ninguém enxerga.
    static let minimumIndicatorSide: CGFloat = 8

    /// O tamanho do minimapa.
    let size: CGSize
    /// Pontos do minimapa por ponto do mural.
    let scale: CGFloat
    /// Onde a origem do mural, (0, 0), cai no minimapa.
    let offset: CGPoint
    /// A caixa que coube, já em pontos do minimapa: é até onde um clique alcança.
    let box: CGRect

    /// - Parameters:
    ///   - content: a caixa do conteúdo, em pontos do mural (`MinimapContent.bounds`).
    ///   - size: o tamanho do minimapa.
    /// - Returns: `nil` se não há nada finito para mostrar.
    init?(content: CGRect?, size: CGSize, margin: CGFloat = MinimapGeometry.margin) {
        guard let union = content, !union.isNull, union.isFinite, size.width > 0, size.height > 0 else { return nil }

        let available = CGSize(width: max(size.width - 2 * margin, 1), height: max(size.height - 2 * margin, 1))
        // Uma caixa de largura ou altura zero (um só traço reto) conta como 1 ponto, para a escala não estourar.
        let boxWidth = max(union.width, 1)
        let boxHeight = max(union.height, 1)
        let scale = min(available.width / boxWidth, available.height / boxHeight)
        guard scale.isFinite, scale > 0 else { return nil }

        let drawn = CGSize(width: boxWidth * scale, height: boxHeight * scale)
        // Centraliza a caixa no minimapa; a sobra do lado menor fica igual dos dois lados.
        let origin = CGPoint(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
        self.size = size
        self.scale = scale
        offset = CGPoint(x: origin.x - union.minX * scale, y: origin.y - union.minY * scale)
        box = CGRect(origin: origin, size: drawn)
    }

    /// Do mural para o minimapa.
    func point(forMural point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * scale + offset.x, y: point.y * scale + offset.y)
    }

    func rect(forMural rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX * scale + offset.x, y: rect.minY * scale + offset.y, width: rect.width * scale, height: rect.height * scale)
    }

    /// Do minimapa para o mural. Um ponto fora da caixa (o ponteiro arrastado para além da borda) vale o ponto mais próximo
    /// dela, para o arrasto parar na beira do mural em vez de lançar a janela para o vazio.
    func muralPoint(forMinimap point: CGPoint) -> CGPoint {
        let clamped = CGPoint(
            x: min(max(point.x, box.minX), box.maxX), y: min(max(point.y, box.minY), box.maxY))
        return CGPoint(x: (clamped.x - offset.x) / scale, y: (clamped.y - offset.y) / scale)
    }

    /// A espessura da tira que marca a janela quando ela está toda fora da caixa, em pontos do minimapa.
    static let outsideStripThickness: CGFloat = 3

    /// O retângulo da janela no minimapa, recortado na caixa e nunca menor que `minimumIndicatorSide` (cresce em volta do
    /// mesmo centro, sem sair da caixa). Com a janela toda fora do conteúdo, vira uma tira fina de `outsideStripThickness` na
    /// borda mais próxima, do comprimento mínimo, na altura (ou largura) em que a janela está: dá para ver para que lado ir.
    func indicatorRect(forVisible visible: CGRect) -> CGRect {
        let mapped = rect(forMural: visible)
        let clipped = mapped.intersection(box)
        let minimum = Self.minimumIndicatorSide
        if !clipped.isNull, clipped.width > 0, clipped.height > 0 {
            // O mínimo cresce em volta do centro do que a janela mostra, mesmo passando um pouco da caixa: a margem do
            // minimapa (maior que meio mínimo) acomoda a sobra. Empurrar para dentro da caixa deslocaria o centro, e o
            // indicador deixaria de apontar onde a janela está.
            let width = max(clipped.width, minimum)
            let height = max(clipped.height, minimum)
            return Self.inside(
                CGRect(x: clipped.midX - width / 2, y: clipped.midY - height / 2, width: width, height: height),
                CGRect(origin: .zero, size: size))
        }
        // Quanto a janela passa de cada borda (zero se está entre elas naquele eixo).
        let gapX = max(box.minX - mapped.maxX, mapped.minX - box.maxX, 0)
        let gapY = max(box.minY - mapped.maxY, mapped.minY - box.maxY, 0)
        let thickness = Self.outsideStripThickness
        if gapX >= gapY {
            let strip = CGRect(
                x: mapped.midX < box.midX ? box.minX : box.maxX - thickness, y: mapped.midY - minimum / 2, width: thickness,
                height: minimum)
            return Self.inside(strip, box)
        }
        let strip = CGRect(
            x: mapped.midX - minimum / 2, y: mapped.midY < box.midY ? box.minY : box.maxY - thickness, width: minimum,
            height: thickness)
        return Self.inside(strip, box)
    }

    /// Desloca `rect` para dentro de `container`, quando cabe (o tamanho não muda).
    private static func inside(_ rect: CGRect, _ container: CGRect) -> CGRect {
        var result = rect
        if result.width <= container.width {
            result.origin.x = min(max(result.minX, container.minX), container.maxX - result.width)
        }
        if result.height <= container.height {
            result.origin.y = min(max(result.minY, container.minY), container.maxY - result.height)
        }
        return result
    }

    // MARK: Conta que não depende de uma geometria

    /// O tamanho do minimapa para um conteúdo: a proporção dele dentro do teto de `maximum`, sem ficar fino demais para
    /// clicar (um mural comprido ganha um minimapa baixo, mas não de 6 pontos). Sem conteúdo, o teto.
    static func frameSize(
        forContent content: CGRect?, maximum: CGSize = MinimapGeometry.maximumSize, minimumSide: CGFloat = 64
    ) -> CGSize {
        guard let content, !content.isNull, content.isFinite, content.width > 0, content.height > 0 else { return maximum }
        let fit = min(maximum.width / content.width, maximum.height / content.height)
        return CGSize(
            width: min(max(content.width * fit, minimumSide), maximum.width),
            height: min(max(content.height * fit, minimumSide), maximum.height))
    }

    /// A rolagem que põe o centro da janela em `center` (pontos do mural). É a conta do "Ajustar à Janela"
    /// (`origin + centro × zoom − janela / 2`), já limitada ao que o mural consegue rolar.
    ///
    /// - Parameters:
    ///   - origin: onde o mural começa dentro da área rolável (`CanvasZoom.origin`, a folga antes dos cartões).
    ///   - contentSize: o tamanho da área rolável; sem ele, o resultado não é limitado. A conta é sem recuos, e o intervalo vai de 0
    ///     a `contentSize − janela`; com a barra da janela e a lista por cima do mural, quem chama desconta os recuos do começo
    ///     (`CanvasZoomController.scroll(toCenter:)`).
    static func scrollTarget(
        center: CGPoint, zoom: CGFloat, viewport: CGSize, origin: CGPoint, contentSize: CGSize? = nil
    ) -> CGPoint {
        let proposed = CGPoint(
            x: origin.x + center.x * zoom - viewport.width / 2,
            y: origin.y + center.y * zoom - viewport.height / 2)
        guard let contentSize else { return proposed }
        return CGPoint(
            x: min(max(proposed.x, 0), max(0, contentSize.width - viewport.width)),
            y: min(max(proposed.y, 0), max(0, contentSize.height - viewport.height)))
    }

    /// Se o minimapa tem o que mostrar: o mural, no zoom de agora, passa da janela na largura ou na altura. Quando cabe
    /// inteiro, não há para onde navegar. Só usa o que muda devagar (zoom, tamanho da janela e conteúdo), nunca a rolagem.
    static func exceedsWindow(content: CGRect?, zoom: CGFloat, viewport: CGSize, tolerance: CGFloat = 1) -> Bool {
        guard let content, !content.isNull, content.isFinite, zoom > 0, viewport.width > 0, viewport.height > 0 else {
            return false
        }
        return content.width * zoom > viewport.width + tolerance || content.height * zoom > viewport.height + tolerance
    }

    /// Quanto do conteúdo a janela mostra, de 0 a 1 (a área do conteúdo dentro da janela sobre a área do conteúdo). Um
    /// conteúdo sem área (um só traço reto) vale 1 se a janela o toca e 0 se não.
    static func visibleFraction(visible: CGRect, content: CGRect) -> Double {
        guard !content.isNull, content.isFinite, !visible.isNull, visible.isFinite else { return 0 }
        guard content.width > 0, content.height > 0 else {
            // `CGRect.intersects` trata o retângulo sem área como se não tocasse em nada; aqui encostar na borda conta.
            let touchesX = visible.minX <= content.maxX && content.minX <= visible.maxX
            let touchesY = visible.minY <= content.maxY && content.minY <= visible.maxY
            return touchesX && touchesY ? 1 : 0
        }
        let shared = content.intersection(visible)
        guard !shared.isNull else { return 0 }
        return min(max(Double((shared.width * shared.height) / (content.width * content.height)), 0), 1)
    }
}

extension CGRect {
    /// Sem `NaN` nem infinito em nenhum dos quatro valores.
    fileprivate nonisolated var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && width.isFinite && height.isFinite
    }
}
