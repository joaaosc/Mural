import CoreGraphics
import Foundation
import MuralKit

/// Baixa e decodifica a capa de um livro: só endereços de `isStoreArtworkURL`, pelo mesmo buscador limitado das capas de música,
/// com uma memória pequena para a lista não baixar de novo a cada linha que reaparece na rolagem.
nonisolated enum BookCoverLoader {
    /// Maior lado, em pixels, da imagem guardada: 150 pt a 2x são 300; sobra para a prévia em tela de densidade maior.
    static let maximumPixelSize = 900
    /// O lado pedido à loja: o mesmo da prévia grande da busca (`BookSearchDecoder.coverURLs`), então a capa que a busca já baixou
    /// está na memória quando o cartão a pede.
    static let coverSide = 600
    /// Uma capa de EPUB ou da rede é entrada de fora: vale o teto das miniaturas (capa de verdade tem menos de 12 megapixels).
    static let maximumSourcePixels = ThumbnailLoader.maximumSourcePixels
    /// Teto de memória das capas guardadas (só a contagem deixaria 60 capas de ~3 MB, 180 MB).
    private static let cacheByteLimit = 48 * 1024 * 1024
    /// `NSCache` é seguro entre threads; o SDK só não o marca como `Sendable`.
    private nonisolated(unsafe) static let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.countLimit = 60
        cache.totalCostLimit = cacheByteLimit
        return cache
    }()

    /// Bytes que a imagem ocupa decodificada (4 por pixel).
    static func cost(of image: CGImage) -> Int {
        image.width * image.height * 4
    }

    static func cached(_ url: URL) -> CGImage? {
        cache.object(forKey: url as NSURL)
    }

    /// `nil` se o endereço não for da loja, o download falhar ou a imagem não decodificar.
    static func load(_ url: URL, using fetcher: any MusicArtworkFetching) async -> CGImage? {
        if let hit = cached(url) { return hit }
        guard BookSearchDecoder.isStoreArtworkURL(url), let data = try? await fetcher.fetchArtwork(at: url) else { return nil }
        guard !Task.isCancelled, let image = await decode(data) else { return nil }
        cache.setObject(image, forKey: url as NSURL, cost: cost(of: image))
        return image
    }

    /// Decodifica já reduzida (o maior lado não passa de `maxPixelSize`); `nil` se os bytes não forem uma imagem ou se ela
    /// declarar mais de `maxSourcePixels` (ou não declarar tamanho: na dúvida, recusa).
    @concurrent static func decode(
        _ data: Data, maxPixelSize: Int = maximumPixelSize, maxSourcePixels: Int = maximumSourcePixels
    ) async -> CGImage? {
        ThumbnailLoader.image(from: data, maxPixelSize: maxPixelSize, maxSourcePixels: maxSourcePixels)
    }
}
