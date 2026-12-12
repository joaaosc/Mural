import AVFoundation
import ImageIO
import MuralKit
import PDFKit
import os

/// Gera imagens reduzidas de fotos, vídeos e PDFs fora da thread principal.
enum ThumbnailLoader {
    @concurrent
    nonisolated static func cgImage(for url: URL, kind: ItemKind, maxPixelSize: Int) async -> CGImage? {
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
            image = await BookCoverLoader.decode(data, maxPixelSize: maxPixelSize)
        case .pdf:
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let scale = CGFloat(maxPixelSize) / max(bounds.width, bounds.height, 1)
            let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            image = page.thumbnail(of: size, for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
        case .text, .checklist, .sticky, .link, .reminder, .music, .contact, .folder, .audio, .fileReference, .appLink:
            return nil
        }
        return Task.isCancelled ? nil : image
    }

    /// O ImageIO espera, por dentro, por uma thread de prioridade padrão. Decodificar nessa mesma prioridade evita a
    /// inversão de prioridade que o Xcode aponta como "Hang Risk" quando a miniatura foi pedida pela interface. A espera
    /// é por continuação, sem parar uma thread do executor Swift; o `ThumbnailCache` já limita quantas rodam juntas.
    private nonisolated static let imageDecodeQueue = DispatchQueue(
        label: "com.joaocosta.Mural.thumbnail-decode",
        qos: .default,
        attributes: .concurrent
    )

    private nonisolated static func imageThumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard
            let source = CGImageSourceCreateWithURL(
                url as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary
            ),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
            width.isFinite, height.isFinite, width > 0, height > 0,
            width * height <= Double(BookCoverLoader.maximumSourcePixels)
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
    private nonisolated(unsafe) let generator: AVAssetImageGenerator

    nonisolated init(url: URL, maxPixelSize: Int) {
        generator = AVAssetImageGenerator(asset: AVURLAsset.local(url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
    }

    nonisolated func image(at time: CMTime) async -> CGImage? {
        try? await generator.image(at: time).image
    }

    nonisolated func cancel() {
        generator.cancelAllCGImageGeneration()
    }
}
