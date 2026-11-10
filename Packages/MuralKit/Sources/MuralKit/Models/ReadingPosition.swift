import Foundation

/// Posição persistida de leitura. IDs de conteúdo são UUIDs de `BoardItem`;
/// `BoardID` fica reservado para a identidade do mural.
public enum ReadingPosition: Codable, Equatable, Sendable {
    case collection(
        folderID: UUID,
        firstVisibleItemID: UUID?,
        relativeOffset: Double,
        fallbackContentY: Double
    )
    /// `fraction` (0 a 1) é o ponto do texto que estava no alto, em proporção da altura do conteúdo: sobrevive a mudanças
    /// de largura e de escala. Ausente nas posições gravadas antes dele; aí vale só o Y absoluto.
    case item(itemID: UUID, visibleContentY: Double, fraction: Double? = nil)
    /// `isAutoFit` diz se o PDF estava no ajuste automático à janela. Ausente nas posições antigas.
    case pdf(itemID: UUID, pageIndex: Int, scale: Double, pointInPage: BoardPoint, isAutoFit: Bool? = nil)
    /// Livro (EPUB): `spineIndex` é o capítulo na ordem de leitura linear, e `fraction` (0 a 1) o ponto do capítulo que estava no
    /// alto, em proporção da altura dele: sobrevive a mudanças de largura e do tamanho do texto.
    case book(itemID: UUID, spineIndex: Int, fraction: Double)

    public var targetItemID: UUID {
        switch self {
        case .collection(let folderID, _, _, _): folderID
        case .item(let itemID, _, _), .pdf(let itemID, _, _, _, _), .book(let itemID, _, _): itemID
        }
    }

    /// Captura a âncora mais estável disponível numa coleção. `visibleRect` e os
    /// frames estão no mesmo espaço de conteúdo do `ScrollGeometry`.
    public static func collectionSnapshot(
        folderID: UUID,
        visibleRect: CGRect,
        itemFrames: [(id: UUID, frame: CGRect)]
    ) -> ReadingPosition {
        let first = itemFrames.first {
            $0.frame.maxY > visibleRect.minY && $0.frame.minY < visibleRect.maxY
        }
        let relativeOffset = first.map { max(0, visibleRect.minY - $0.frame.minY) } ?? 0
        return .collection(
            folderID: folderID,
            firstVisibleItemID: first?.id,
            relativeOffset: relativeOffset,
            fallbackContentY: max(0, visibleRect.minY))
    }

    /// Calcula o Y de restauração da coleção. O item é preferido; se ele não
    /// existir mais, o fallback é usado e limitado ao intervalo alcançável.
    public static func collectionTargetY(
        _ position: ReadingPosition,
        itemFrame: CGRect?,
        contentHeight: CGFloat,
        viewportHeight: CGFloat,
        contentInsetsTop: CGFloat = 0,
        contentInsetsBottom: CGFloat = 0
    ) -> CGFloat? {
        guard case .collection(_, _, let relativeOffset, let fallbackContentY) = position else { return nil }
        let proposed = itemFrame.map { $0.minY + relativeOffset } ?? fallbackContentY
        let minimum = -contentInsetsTop
        let maximum = max(minimum, contentHeight - viewportHeight + contentInsetsBottom)
        return min(max(minimum, proposed), maximum)
    }

    /// Limita uma posição vertical de conteúdo aos limites reais de um
    /// `ScrollGeometry`, incluindo insets assimétricos.
    public static func itemTargetY(
        _ position: ReadingPosition,
        contentHeight: CGFloat,
        viewportHeight: CGFloat,
        contentInsetsTop: CGFloat = 0,
        contentInsetsBottom: CGFloat = 0
    ) -> CGFloat? {
        guard case .item(_, let visibleContentY, let fraction) = position else { return nil }
        let minimum = -contentInsetsTop
        let maximum = max(minimum, contentHeight - viewportHeight + contentInsetsBottom)
        // Com a fração, o mesmo trecho do texto volta ao alto mesmo que a altura tenha mudado (outra largura ou escala).
        // Com a altura igual, fração × altura é o próprio Y gravado.
        var proposed = visibleContentY
        if let fraction, fraction.isFinite, contentHeight > 0 {
            proposed = min(max(0, fraction), 1) * contentHeight
        }
        return min(max(minimum, proposed), maximum)
    }

    /// Posição de leitura de uma nota ou lista: o Y visível e a fração do texto que ele representa.
    public static func itemSnapshot(itemID: UUID, visibleContentY: Double, contentHeight: Double) -> ReadingPosition {
        let y = max(0, visibleContentY.isFinite ? visibleContentY : 0)
        let fraction: Double? = contentHeight.isFinite && contentHeight > 0 ? min(y / contentHeight, 1) : nil
        return .item(itemID: itemID, visibleContentY: y, fraction: fraction)
    }

    /// Decide se um PDF estava no ajuste automático. Posições antigas não gravaram o campo: a escala salva conta como
    /// ajuste quando coincide com a do ajuste atual dentro de 1 %.
    public static func pdfWasAutoFit(isAutoFit: Bool?, savedScale: Double, currentFitScale: Double) -> Bool {
        if let isAutoFit { return isAutoFit }
        guard savedScale.isFinite, currentFitScale.isFinite, currentFitScale > 0 else { return false }
        return abs(savedScale - currentFitScale) <= currentFitScale * 0.01
    }

    /// Faz o clamp defensivo dos valores recebidos do PDFKit antes da criação
    /// de um snapshot persistível.
    public static func clampedPDF(
        itemID: UUID,
        pageIndex: Int,
        pageCount: Int,
        scale: Double,
        scaleRange: ClosedRange<Double>,
        pointInPage: BoardPoint,
        pageBounds: CGRect,
        isAutoFit: Bool? = nil
    ) -> ReadingPosition {
        let maxPage = max(0, pageCount - 1)
        let page = min(max(0, pageIndex), maxPage)
        let boundedScale = min(max(scale.isFinite ? scale : scaleRange.lowerBound, scaleRange.lowerBound), scaleRange.upperBound)
        let point = BoardPoint(
            x: min(max(pointInPage.x, pageBounds.minX), pageBounds.maxX),
            y: min(max(pointInPage.y, pageBounds.minY), pageBounds.maxY))
        return .pdf(itemID: itemID, pageIndex: page, scale: boundedScale, pointInPage: point, isAutoFit: isAutoFit)
    }
}
