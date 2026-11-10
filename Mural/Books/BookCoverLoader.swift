import CoreGraphics
import Foundation
import ImageIO

/// Baixa e decodifica a capa de um livro: só endereços de `isStoreArtworkURL`, pelo mesmo buscador limitado das capas de música,
/// com uma memória pequena para a lista não baixar de novo a cada linha que reaparece na rolagem.
nonisolated enum BookCoverLoader {
    /// Maior lado, em pixels, da imagem guardada: 150 pt a 2x são 300; sobra para a prévia em tela de densidade maior.
    static let maximumPixelSize = 900
    /// O lado pedido à loja: o mesmo da prévia grande da busca (`BookSearchDecoder.coverURLs`), então a capa que a busca já baixou
    /// está na memória quando o cartão a pede.
    static let coverSide = 600
    /// `NSCache` é seguro entre threads; o SDK só não o marca como `Sendable`.
    private nonisolated(unsafe) static let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.countLimit = 60
        return cache
    }()

    static func cached(_ url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)
    }

    /// `nil` se o endereço não for da loja, o download falhar ou a imagem não decodificar.
    static func load(_ url: URL, using fetcher: any MusicArtworkFetching) async -> CGImage? {
        if let hit = cached(url) { return hit }
        guard BookSearchDecoder.isStoreArtworkURL(url), let data = try? await fetcher.fetchArtwork(at: url) else { return nil }
        guard !Task.isCancelled, let image = await decode(data) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    /// Decodifica já reduzida (o maior lado não passa de `maxPixelSize`); `nil` se os bytes não forem uma imagem.
    @concurrent static func decode(_ data: Data, maxPixelSize: Int = maximumPixelSize) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
