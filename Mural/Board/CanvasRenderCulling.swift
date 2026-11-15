import CoreGraphics
import Foundation
import MuralKit
import OSLog

/// Seleção geométrica dos elementos que precisam existir na árvore do canvas agora.
/// O frame do `ScrollView` continua cobrindo o mural inteiro; só os elementos fora da
/// janela (com uma margem de pré-carregamento) deixam de construir prévias SwiftUI.
/// Com acessibilidade ativa (`forceAll`), todos os itens ficam na lista: inteiros, sem as prévias distantes, para o VoiceOver e o
/// Controle por Botão, e como elementos leves fora do recorte para os outros clientes (`CanvasAccessibilityMode`).
enum CanvasRenderCulling {
    // A margem excede a histerese de 0,25 janela para atualizar o recorte antes de expor cartões novos.
    static let defaultOverscan: CGFloat = 0.5
    /// Fração da largura (ou da altura) do recorte atual abaixo da qual a viewport conta como encolhida de verdade.
    static let shrinkThreshold: CGFloat = 0.75
    /// Só para medir: mostra se o mural monta tudo no uso normal (`forceAll` liga com a acessibilidade ativa).
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Recorte")

    struct SizeOverride: Equatable {
        let id: UUID
        let size: BoardSize
    }

    struct Key: Equatable {
        let boardID: BoardID
        let generation: UInt64
        let boardRevision: UInt64
        let renderViewport: CGRect
        let alwaysRendered: Set<UUID>
        let alwaysRenderedFreeTexts: Set<UUID>
        let forceAll: Bool
        let resizingItemID: UUID?
        let resizingFreeTextID: UUID?
        let resizingSize: BoardSize?
    }

    struct Snapshot {
        let key: Key
        let items: [BoardItem]
        let freeTexts: [BoardFreeText]
        let diagrams: [BoardDiagram]
        let visualItemIDs: Set<UUID>
        let visualFreeTextIDs: Set<UUID>

        /// No modo dos elementos leves, o item da lista que fica fora do recorte entra como elemento leve, e não inteiro.
        func isStandIn(item id: UUID, mode: CanvasAccessibilityMode) -> Bool {
            mode == .standIns && !visualItemIDs.contains(id)
        }

        func isStandIn(freeText id: UUID, mode: CanvasAccessibilityMode) -> Bool {
            mode == .standIns && !visualFreeTextIDs.contains(id)
        }
    }

    final class Cache {
        private var snapshot: Snapshot?

        func content(
            for key: Key,
            items: [BoardItem],
            freeTexts: [BoardFreeText],
            diagrams: [BoardDiagram] = [],
            viewport: CGRect,
            alwaysRendered: Set<UUID>,
            alwaysRenderedFreeTexts: Set<UUID>,
            forceAll: Bool,
            itemSizes: [UUID: BoardSize],
            freeTextSizes: [UUID: BoardSize],
            itemSizeOverride: SizeOverride? = nil,
            freeTextSizeOverride: SizeOverride? = nil
        ) -> Snapshot {
            if let snapshot, snapshot.key == key {
                return snapshot
            }
            let content: (items: [BoardItem], freeTexts: [BoardFreeText])
            let visibleDiagrams = forceAll ? diagrams : CanvasRenderCulling.visibleDiagrams(diagrams, in: viewport)
            if viewport.isEmpty {
                // A extensão do ScrollView independe dos filhos. Aguarda a geometria sem
                // materializar um mural inteiro no primeiro layout; preserva interações ativas.
                content = (items.filter { alwaysRendered.contains($0.id) }, freeTexts.filter { alwaysRenderedFreeTexts.contains($0.id) })
            } else {
                content = (
                    visibleItems(
                        items,
                        in: viewport,
                        alwaysInclude: alwaysRendered,
                        forceAll: false,
                        displayedSizes: itemSizes,
                        sizeOverride: itemSizeOverride),
                    visibleFreeTexts(
                        freeTexts,
                        in: viewport,
                        alwaysInclude: alwaysRenderedFreeTexts,
                        forceAll: false,
                        displayedSizes: freeTextSizes,
                        sizeOverride: freeTextSizeOverride
                    )
                )
            }
            let next = Snapshot(
                key: key,
                items: forceAll ? items : content.items,
                freeTexts: forceAll ? freeTexts : content.freeTexts,
                diagrams: visibleDiagrams,
                visualItemIDs: Set(content.items.map(\.id)),
                visualFreeTextIDs: Set(content.freeTexts.map(\.id)))
            snapshot = next
            CanvasRenderCulling.logger.debug(
                "montados \(next.items.count + next.freeTexts.count) de \(items.count + freeTexts.count), forceAll \(forceAll)")
            return next
        }
    }

    static func logicalVisibleRect(_ visibleRect: CGRect, zoom: CGFloat) -> CGRect {
        guard zoom.isFinite, zoom > 0,
            visibleRect.minX.isFinite, visibleRect.minY.isFinite,
            visibleRect.width.isFinite, visibleRect.height.isFinite,
            !visibleRect.isEmpty
        else { return .zero }

        return CGRect(
            x: visibleRect.minX / zoom,
            y: visibleRect.minY / zoom,
            width: visibleRect.width / zoom,
            height: visibleRect.height / zoom)
    }

    /// Recalcula imediatamente a janela lógica quando o zoom confirmado muda.
    /// Se a geometria real ainda não existe, conserva o último recorte conhecido:
    /// evita descartar as prévias atuais e reconstruí-las no próximo layout.
    static func viewportAfterZoom(current: CGRect, visibleRect: CGRect, zoom: CGFloat) -> CGRect {
        let updated = logicalVisibleRect(visibleRect, zoom: zoom)
        return updated.isEmpty ? current : updated
    }

    /// Só troca a seleção renderizada quando a viewport sai da faixa de pré-carregamento.
    /// Isso evita refazer a árvore a cada pixel de rolagem, mas garante que a próxima
    /// região já esteja pronta antes de entrar na tela.
    ///
    /// Mudar de tamanho dentro da faixa também não atualiza: a animação da barra lateral muda a largura do canvas a cada quadro, e
    /// refazer o recorte em todos custaria o `body` de todos os cartões e a tinta inteira. Nada fica sem prévia por isso, porque o
    /// pré-carregamento (`defaultOverscan`, 0,5) é maior que a faixa (0,25). Só encolher de verdade (abaixo de `shrinkThreshold` da
    /// largura ou da altura) atualiza, para largar o que a janela menor não mostra mais.
    static func shouldUpdateViewport(current: CGRect, next: CGRect) -> Bool {
        guard !next.isEmpty else { return false }
        guard !current.isEmpty else { return true }
        guard next.width >= current.width * shrinkThreshold, next.height >= current.height * shrinkThreshold else { return true }

        let hysteresis = current.insetBy(dx: -max(current.width * 0.25, 1), dy: -max(current.height * 0.25, 1))
        return !hysteresis.contains(next)
    }

    static func visibleItems(
        _ items: [BoardItem],
        in logicalViewport: CGRect,
        alwaysInclude: Set<UUID> = [],
        overscan: CGFloat = defaultOverscan,
        forceAll: Bool = false,
        displayedSizes: [UUID: BoardSize] = [:],
        sizeOverride: SizeOverride? = nil
    ) -> [BoardItem] {
        guard !forceAll, !logicalViewport.isEmpty,
            logicalViewport.minX.isFinite, logicalViewport.minY.isFinite,
            logicalViewport.width.isFinite, logicalViewport.height.isFinite,
            overscan.isFinite, overscan >= 0
        else { return items }

        let extraWidth = max(logicalViewport.width, 1) * overscan
        let extraHeight = max(logicalViewport.height, 1) * overscan
        let renderRect = logicalViewport.insetBy(dx: -extraWidth, dy: -extraHeight)
        var visible: [BoardItem] = []
        visible.reserveCapacity(min(items.count, 128))
        for item in items {
            if alwaysInclude.contains(item.id)
                || frame(of: item, displayedSize: displayedSizes[item.id], sizeOverride: sizeOverride).intersects(renderRect)
            {
                visible.append(item)
            }
        }
        return visible
    }

    static func visibleFreeTexts(
        _ freeTexts: [BoardFreeText],
        in logicalViewport: CGRect,
        alwaysInclude: Set<UUID> = [],
        overscan: CGFloat = defaultOverscan,
        forceAll: Bool = false,
        displayedSizes: [UUID: BoardSize] = [:],
        sizeOverride: SizeOverride? = nil
    ) -> [BoardFreeText] {
        guard !forceAll, !logicalViewport.isEmpty,
            logicalViewport.minX.isFinite, logicalViewport.minY.isFinite,
            logicalViewport.width.isFinite, logicalViewport.height.isFinite,
            overscan.isFinite, overscan >= 0
        else { return freeTexts }

        let extraWidth = max(logicalViewport.width, 1) * overscan
        let extraHeight = max(logicalViewport.height, 1) * overscan
        let renderRect = logicalViewport.insetBy(dx: -extraWidth, dy: -extraHeight)
        var visible: [BoardFreeText] = []
        visible.reserveCapacity(min(freeTexts.count, 128))
        for freeText in freeTexts {
            if alwaysInclude.contains(freeText.id)
                || frame(of: freeText, displayedSize: displayedSizes[freeText.id], sizeOverride: sizeOverride).intersects(renderRect)
            {
                visible.append(freeText)
            }
        }
        return visible
    }

    /// Os diagramas que tocam a área desenhada (com a mesma folga dos cartões). Sem área medida ainda, nenhum: como nos cartões,
    /// o primeiro layout não monta o mural inteiro.
    static func visibleDiagrams(
        _ diagrams: [BoardDiagram], in logicalViewport: CGRect, overscan: CGFloat = defaultOverscan
    ) -> [BoardDiagram] {
        guard !logicalViewport.isEmpty else { return [] }
        let renderRect = logicalViewport.insetBy(
            dx: -max(logicalViewport.width, 1) * overscan, dy: -max(logicalViewport.height, 1) * overscan)
        return diagrams.filter {
            CGRect(x: $0.position.x, y: $0.position.y, width: $0.drawnSize.width, height: $0.drawnSize.height).intersects(renderRect)
        }
    }

    private static func frame(
        of item: BoardItem, displayedSize: BoardSize? = nil, sizeOverride: SizeOverride? = nil
    ) -> CGRect {
        let size: BoardSize
        if let sizeOverride, sizeOverride.id == item.id {
            size = sizeOverride.size
        } else {
            size = displayedSize ?? boardSize(of: item)
        }
        return CGRect(
            x: item.position.x,
            y: item.position.y,
            width: size.width,
            height: size.height)
    }

    private static func frame(
        of freeText: BoardFreeText, displayedSize: BoardSize? = nil, sizeOverride: SizeOverride? = nil
    ) -> CGRect {
        let size: BoardSize
        if let sizeOverride, sizeOverride.id == freeText.id {
            size = sizeOverride.size
        } else {
            size = displayedSize ?? boardSize(of: freeText)
        }
        return CGRect(
            x: freeText.position.x,
            y: freeText.position.y,
            width: size.width,
            height: size.height)
    }

    private static func boardSize(of item: BoardItem) -> BoardSize {
        let size = BoardLayout.size(of: item)
        return BoardSize(width: size.width, height: size.height)
    }

    private static func boardSize(of freeText: BoardFreeText) -> BoardSize {
        let size = BoardLayout.size(of: freeText)
        return BoardSize(width: size.width, height: size.height)
    }
}
