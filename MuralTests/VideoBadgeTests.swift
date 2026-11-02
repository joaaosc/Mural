import CoreGraphics
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@MainActor
struct VideoBadgeTests {
    /// Luminância média (0 a 1) de um retângulo da view desenhada fora da tela, em pontos a partir do canto de cima.
    private func meanLuminance(_ content: some View, size: CGSize, in rect: CGRect) throws -> Double {
        let renderer = ImageRenderer(content: content.frame(width: size.width, height: size.height))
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
        var total = 0.0
        var count = 0.0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let i = (y * image.width + x) * 4
                total += 0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])
                count += 1
            }
        }
        return total / count / 255
    }

    @Test("O cartão de vídeo desenha a pílula escura no canto de baixo à esquerda, em relação à foto")
    func videoCardDrawsBadge() throws {
        let size = CGSize(width: 150, height: 190)
        let badgeArea = CGRect(x: 10, y: 190 - 32, width: 26, height: 18)
        let farArea = CGRect(x: 100, y: 20, width: 30, height: 30)
        let video = MediaCardBadgeHost(kind: .video, background: .white)
        let photo = MediaCardBadgeHost(kind: .image, background: .white)
        let videoBadge = try meanLuminance(video, size: size, in: badgeArea)
        let photoBadge = try meanLuminance(photo, size: size, in: badgeArea)
        #expect(videoBadge < photoBadge - 0.15, "a pílula deveria escurecer o canto: \(videoBadge) contra \(photoBadge)")
        let videoFar = try meanLuminance(video, size: size, in: farArea)
        let photoFar = try meanLuminance(photo, size: size, in: farArea)
        #expect(abs(videoFar - photoFar) < 0.02, "o resto do quadro não muda: \(videoFar) contra \(photoFar)")
    }

    private struct MediaCardBadgeHost: View {
        let kind: ItemKind
        let background: Color
        var body: some View {
            // Sem arquivo, a miniatura não desenha nada; o fundo claro faz o papel do quadro do vídeo.
            MediaCard(url: nil, kind: kind).background(background)
        }
    }
}
