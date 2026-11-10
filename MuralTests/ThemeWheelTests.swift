import SwiftUI
import Testing

@testable import Mural

@Suite("Roda de cor do tema próprio")
@MainActor
struct ThemeWheelTests {
    private let size = CGSize(width: ThemeWheelView.diameter, height: ThemeWheelView.diameter)

    /// A roda desenhada de verdade (o shader roda no `ImageRenderer`), com o marcador longe dos pontos lidos.
    private var wheel: some View {
        ThemeWheelView(hue: .constant(200), saturation: .constant(0.6), identifier: "roda")
    }

    @Test("O shader pinta o matiz no ângulo certo, a saturação pela distância ao centro e deixa o fora do círculo vazio")
    func shaderPaintsHueAndSaturation() throws {
        let center = ThemeWheelView.diameter / 2
        let offset = CGFloat(60)
        let saturation = Double(offset / center) * PaletteRecipe.customSaturationRange.upperBound
        // O ângulo cresce no sentido horário a partir do alto: 0 no alto, 90 à direita, 270 à esquerda.
        let samples: [(hue: Double, point: CGPoint)] = [
            (0, CGPoint(x: center, y: center - offset)),
            (90, CGPoint(x: center + offset, y: center)),
            (270, CGPoint(x: center - offset, y: center)),
        ]
        for (hue, point) in samples {
            let expected = PaletteRGB.hsl(hue: hue, saturation: saturation, lightness: ThemeWheelView.lightness)
            let pixel = try RenderedPixel.read(wheel, size: size, at: point)
            #expect(pixel.alpha > 0.99, "matiz \(hue): \(pixel)")
            #expect(abs(pixel.red - expected.red) < 0.03, "matiz \(hue): \(pixel), esperado \(expected)")
            #expect(abs(pixel.green - expected.green) < 0.03, "matiz \(hue): \(pixel), esperado \(expected)")
            #expect(abs(pixel.blue - expected.blue) < 0.03, "matiz \(hue): \(pixel), esperado \(expected)")
        }

        let middle = try RenderedPixel.read(wheel, size: size, at: CGPoint(x: center, y: center))
        #expect(middle.isNeutral, "no centro a saturação é zero: \(middle)")
        #expect(abs(middle.red - ThemeWheelView.lightness) < 0.03, "\(middle)")

        let corner = try RenderedPixel.read(wheel, size: size, at: CGPoint(x: 2, y: 2))
        #expect(corner.alpha < 0.01, "fora do círculo não há cor: \(corner)")
    }
}
