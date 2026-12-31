import CoreGraphics
import Foundation
import MuralKit

nonisolated enum BookCoverLoader {
    /// Maior lado, em pixels, da imagem guardada: 150 pt a 2x são 300; sobra para a prévia em tela de densidade maior.
    static let maximumPixelSize = 900
    /// Uma capa de EPUB é entrada de fora: vale o teto das miniaturas (capa de verdade tem menos de 12 megapixels).
    static let maximumSourcePixels = ThumbnailLoader.maximumSourcePixels
    /// Decodifica já reduzida (o maior lado não passa de `maxPixelSize`); `nil` se os bytes não forem uma imagem ou se ela
    /// declarar mais de `maxSourcePixels` (ou não declarar tamanho: na dúvida, recusa).
    @concurrent static func decode(
        _ data: Data, maxPixelSize: Int = maximumPixelSize, maxSourcePixels: Int = maximumSourcePixels
    ) async -> CGImage? {
        ThumbnailLoader.image(from: data, maxPixelSize: maxPixelSize, maxSourcePixels: maxSourcePixels)
    }
}
