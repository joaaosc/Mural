import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// O teto em bytes do cache de miniaturas, com a API de sempre: o cache não pode guardar mais que o teto padrão.
@MainActor
struct ThumbnailCacheMemoryTests {
    @Test("Passando do teto em bytes, sai a miniatura usada há mais tempo")
    func byteLimitEvictsLeastRecentlyUsed() async {
        // Três imagens de ~26 MB somam ~79 MB, acima do teto padrão; duas cabem.
        let images = [bigImage(), bigImage(), bigImage()]
        let cache = ThumbnailCache(loader: { request in await MainActor.run { images[request.maxPixelSize] } })
        let requests = (0..<3).map { ThumbnailRequest(url: URL(filePath: "/tmp/foto-\($0).jpg"), kind: .image, maxPixelSize: $0) }

        _ = await cache.image(for: requests[0])
        _ = await cache.image(for: requests[1])
        // A primeira volta à tela: passa a ser a mais recente, e a segunda é a que sai.
        #expect(cache.cachedImage(for: requests[0]) != nil)
        _ = await cache.image(for: requests[2])

        #expect(cache.cachedImage(for: requests[0]) != nil)
        #expect(cache.cachedImage(for: requests[1]) == nil)
        #expect(cache.cachedImage(for: requests[2]) != nil)
    }
}

/// Uma imagem de 4 096 × 1 600 pixels (~26 MB de pixels) sem desenhar nada: o cache conta `bytesPerRow × height`.
private func bigImage() -> CGImage? {
    let width = 4_096
    let height = 1_600
    guard let provider = CGDataProvider(data: Data(count: width * 4 * height) as CFData) else { return nil }
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}
