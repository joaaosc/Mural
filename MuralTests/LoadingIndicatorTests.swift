import CoreGraphics
import SwiftUI
import Testing

@testable import Mural

@MainActor
struct LoadingIndicatorTests {
    /// Conta os pixels com alguma opacidade numa view desenhada fora da tela.
    private func drawnPixels(_ content: some View) throws -> Int {
        let renderer = ImageRenderer(content: content.frame(width: 40, height: 40))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        try #require(drawn)
        return stride(from: 3, to: bytes.count, by: 4).filter { bytes[$0] > 0 }.count
    }

    @Test("O indicador desenha mesmo sob o filtro do mural desligado")
    func drawsUnderDisabledShader() throws {
        let shader = ShaderLibrary.default.muralCardEmphasis(.color(Theme.canvas), .float(1))
        let pixels = try drawnPixels(LoadingIndicator().colorEffect(shader, isEnabled: false))
        #expect(pixels > 20, "o indicador deveria desenhar o símbolo sob o filtro: \(pixels) pixels")
    }
}
