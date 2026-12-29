import AVFoundation
import CoreGraphics
import ImageIO
import os

/// Gera imagens reduzidas de fotos, vídeos, PDFs e capas de EPUB fora da thread principal. Serve ao app e às extensões do Finder.
public enum ThumbnailLoader {
    /// Teto de pixels da imagem DE ORIGEM (largura × altura declaradas): um PNG pequeno em bytes pode declarar dezenas de milhares de
    /// pixels de lado. 100 megapixels são ~400 MB decodificados.
    public static let maximumSourcePixels = 100_000_000

    @concurrent
    public static func cgImage(for url: URL, kind: ItemKind, maxPixelSize: Int) async -> CGImage? {
        let signpost = MuralSignposts.media.beginInterval("Decodificar miniatura")
        defer { MuralSignposts.media.endInterval("Decodificar miniatura", signpost) }
        guard maxPixelSize > 0, !Task.isCancelled else { return nil }

        let image: CGImage?
        switch kind {
        case .image:
            image = await withCheckedContinuation { continuation in
                imageDecodeQueue.async(qos: .default, flags: .enforceQoS) {
                    continuation.resume(returning: imageThumbnail(at: url, maxPixelSize: maxPixelSize))
                }
            }
        case .video:
            let generator = CancellableVideoThumbnailGenerator(url: url, maxPixelSize: maxPixelSize)
            image = await withTaskCancellationHandler {
                guard !Task.isCancelled else { return nil }
                return await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600))
            } onCancel: {
                generator.cancel()
            }
        case .book:
            // A capa declarada no próprio EPUB; livro sem capa não tem miniatura (o cartão mostra o tecido).
            guard let data = BookFileInfo.read(at: url)?.coverData else { return nil }
            image = self.image(from: data, maxPixelSize: maxPixelSize)
        case .pdf:
            image = pdfThumbnail(at: url, maxPixelSize: maxPixelSize)
        case .text, .checklist, .sticky, .link, .reminder, .music, .contact, .folder, .audio, .fileReference, .appLink, .table, .plot:
            return nil
        }
        return Task.isCancelled ? nil : image
    }

    private static func pdfThumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let document = CGPDFDocument(url as CFURL), let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { return nil }
        let rotated = page.rotationAngle % 180 != 0
        let side = CGFloat(min(maxPixelSize, 4_096))
        let longest = max(box.width, box.height)
        let width = max(1, Int(((rotated ? box.height : box.width) / longest * side).rounded()))
        let height = max(1, Int(((rotated ? box.width : box.height) / longest * side).rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.concatenate(page.getDrawingTransform(.mediaBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }

    /// O ImageIO espera, por dentro, por uma thread de prioridade padrão. Decodificar nessa mesma prioridade evita a
    /// inversão de prioridade que o Xcode aponta como "Hang Risk" quando a miniatura foi pedida pela interface. A espera
    /// é por continuação, sem parar uma thread do executor Swift; o `ThumbnailCache` já limita quantas rodam juntas.
    private static let imageDecodeQueue = DispatchQueue(
        label: "com.joaocosta.Mural.thumbnail-decode",
        qos: .default,
        attributes: .concurrent
    )

    private static func imageThumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        reduced(
            CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            maxPixelSize: maxPixelSize, maxSourcePixels: maximumSourcePixels)
    }

    /// Uma imagem que já está na memória, decodificada reduzida (o maior lado não passa de `maxPixelSize`); `nil` se os bytes não forem
    /// uma imagem ou se ela declarar mais de `maxSourcePixels` (ou não declarar tamanho: na dúvida, recusa).
    public static func image(from data: Data, maxPixelSize: Int, maxSourcePixels: Int = maximumSourcePixels) -> CGImage? {
        reduced(
            CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            maxPixelSize: maxPixelSize, maxSourcePixels: maxSourcePixels)
    }

    private static func reduced(_ source: CGImageSource?, maxPixelSize: Int, maxSourcePixels: Int) -> CGImage? {
        guard let source,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
            width.isFinite, height.isFinite, width > 0, height > 0, width * height <= Double(maxSourcePixels)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Encapsula a geração de vídeo para que o cancelamento do consumidor também pare o trabalho nativo.
/// O SDK não declara `AVAssetImageGenerator` como `Sendable`; o acesso fica limitado ao ciclo de
/// uma única geração, e a operação de cancelamento usa a API nativa para pedidos pendentes.
private final class CancellableVideoThumbnailGenerator: @unchecked Sendable {
    private let generator: AVAssetImageGenerator

    init(url: URL, maxPixelSize: Int) {
        generator = AVAssetImageGenerator(asset: AVURLAsset.local(url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
    }

    func image(at time: CMTime) async -> CGImage? {
        try? await generator.image(at: time).image
    }

    func cancel() {
        generator.cancelAllCGImageGeneration()
    }
}
