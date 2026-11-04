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
    /// A caixa da tinta: o desenho não vira um retângulo por traço.
    case ink

    init(_ item: BoardItem) {
        switch item.kind {
        case .image, .video: self = .media
        case .text, .checklist: self = .paper
        case .sticky: self = .sticky(item.stickyColor ?? .yellow)
        case .folder: self = .folder(item.colorTag)
        case .pdf, .link, .reminder, .music, .contact: self = .neutral
        }
    }

    /// Posição na pilha de desenho (os de baixo primeiro) e um desempate fixo dentro dela. Sem o desempate, a ordem dos grupos
    /// dependeria da ordem do dicionário, que muda a cada execução.
    fileprivate var drawOrder: (Int, String) {
        switch self {
        case .ink: (0, "")
        case .media: (1, "")
        case .paper: (2, "")
        case .neutral: (3, "")
        case .folder(let tag): (4, tag?.rawValue ?? "")
        case .sticky(let color): (5, color.rawValue)
        }
    }
}

/// O que o minimapa desenha de um mural: um retângulo por cartão da raiz e por texto livre, agrupados por estilo (cada grupo vira
/// um só caminho e uma só pintura, em vez de um desenho por cartão), mais a caixa da tinta. Tudo em pontos do mural.
nonisolated struct MinimapContent: Equatable, Sendable {
    struct StyleGroup: Equatable, Sendable {
        let style: MinimapCardStyle
        let frames: [CGRect]
    }

    /// De qual revisão do mural isto saiu (`BoardModel.boardRevision`). As views comparam por ela, não pelos retângulos.
    let revision: UInt64
    /// Do que fica embaixo para o que fica em cima.
    let groups: [StyleGroup]
    /// A união de tudo o que foi desenhado; `nil` num mural vazio.
    let bounds: CGRect?

    /// - Parameters:
    ///   - itemSizes: os tamanhos já calculados dos cartões (`BoardModel.rootItemSizes`); quem faltar é medido na hora.
    ///   - inkBounds: a caixa de todos os traços (`BoardModel.inkBounds`).
    init(
        revision: UInt64 = 0,
        items: [BoardItem],
        itemSizes: [UUID: BoardSize] = [:],
        freeTexts: [BoardFreeText] = [],
        freeTextSizes: [UUID: BoardSize] = [:],
        inkBounds: BoardRect? = nil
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
        if let ink = inkBounds {
            add(CGRect(x: ink.x, y: ink.y, width: ink.width, height: ink.height), as: .ink)
        }

        self.revision = revision
        groups = framesByStyle.map { StyleGroup(style: $0.key, frames: $0.value) }
            .sorted { $0.style.drawOrder < $1.style.drawOrder }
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
/// A caixa que cabe no minimapa é a união do conteúdo com a área que a janela mostra: se a pessoa rolou para além dos cartões,
/// o retângulo da janela continua à vista (a escala diminui) em vez de sair do minimapa.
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
    ///   - visible: a área que a janela mostra agora, em pontos do mural; vazia ou ausente não entra na conta.
    ///   - size: o tamanho do minimapa.
    /// - Returns: `nil` se não há nada finito para mostrar.
    init?(content: CGRect?, visible: CGRect? = nil, size: CGSize, margin: CGFloat = MinimapGeometry.margin) {
        var union = CGRect.null
        if let content, !content.isNull, content.isFinite { union = union.union(content) }
        if let visible, !visible.isEmpty, visible.isFinite { union = union.union(visible) }
        guard !union.isNull, size.width > 0, size.height > 0 else { return nil }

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

    /// O retângulo da janela no minimapa, nunca menor que `minimumIndicatorSide` (cresce em volta do mesmo centro).
    func indicatorRect(forVisible visible: CGRect) -> CGRect {
        let mapped = rect(forMural: visible)
        let width = max(mapped.width, Self.minimumIndicatorSide)
        let height = max(mapped.height, Self.minimumIndicatorSide)
        return CGRect(x: mapped.midX - width / 2, y: mapped.midY - height / 2, width: width, height: height)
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
    ///   - contentSize: o tamanho da área rolável; sem ele, o resultado não é limitado. O canvas não tem margens de conteúdo
    ///     (as da barra de rolagem não contam), então o intervalo vai de 0 a `contentSize − janela`.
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
