import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Mural

/// A capa do EPUB tem o tamanho conferido antes da decodificação.
@Suite("Capas de livro: limites")
struct BookCoverLoaderTests {
    private func pngData(width: Int, height: Int) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test("Imagem acima do teto de megapixels não é decodificada; dentro dele, sai reduzida")
    func refusesHugeDeclaredSize() async throws {
        let data = try pngData(width: 100, height: 60)  // 6.000 pixels
        #expect(await BookCoverLoader.decode(data, maxSourcePixels: 5_999) == nil)
        let image = try #require(await BookCoverLoader.decode(data, maxSourcePixels: 6_000))
        #expect(image.width == 100)
        #expect(await BookCoverLoader.decode(data) != nil, "o teto padrão deixa passar uma capa comum")
        #expect(BookCoverLoader.maximumSourcePixels == 100_000_000)
    }

    @Test("Bytes que não são imagem seguem recusados")
    func refusesGarbage() async {
        #expect(await BookCoverLoader.decode(Data("não sou uma imagem".utf8)) == nil)
    }
}
