import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// O cache de miniaturas encolhe quando o app sai do primeiro plano e segura as imagens de uma capa durante o desenho.
@MainActor
struct ThumbnailCacheReleaseTests {
    private let request = ThumbnailRequest(url: URL(filePath: "/tmp/foto.jpg"), kind: .image, maxPixelSize: 640)

    @Test("Em segundo plano, depois do prazo, o cache é solto")
    func resignActiveReleasesAfterDelay() async {
        let cache = ThumbnailCache(loader: { _ in smallImage() }, backgroundReleaseDelay: .zero)
        _ = await cache.image(for: request)
        #expect(cache.cachedImage(for: request) != nil)

        cache.applicationDidResignActive()
        await cache.backgroundRelease?.value

        #expect(cache.cachedImage(for: request) == nil)
        #expect(cache.storedBytes == 0)
    }

    @Test("Voltar ao primeiro plano antes do prazo cancela a liberação")
    func becomingActiveCancelsRelease() async {
        let cache = ThumbnailCache(loader: { _ in smallImage() }, backgroundReleaseDelay: .seconds(60))
        _ = await cache.image(for: request)

        cache.applicationDidResignActive()
        let pending = cache.backgroundRelease
        cache.applicationDidBecomeActive()
        await pending?.value

        #expect(cache.cachedImage(for: request) != nil)
    }

    @Test("Durante o desenho, as imagens seguras valem mesmo fora do cache")
    func pinnedImagesAreServedWhileDrawing() throws {
        let cache = ThumbnailCache(loader: { _ in nil })
        let image = try #require(smallImage())

        let drawn = cache.withPinned([request: image]) { cache.cachedImage(for: request) }

        #expect(drawn != nil)
        #expect(cache.cachedImage(for: request) == nil)
    }
}

private func smallImage() -> CGImage? {
    guard let provider = CGDataProvider(data: Data(count: 16) as CFData) else { return nil }
    return CGImage(
        width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent)
}
