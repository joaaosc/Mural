import CoreGraphics
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Mural

@MainActor
@Suite("BookCoverView")
struct BookCoverViewTests {
    /// Uma capa de uma cor só, para provar que a imagem entra por cima do tecido.
    private static func solid(red: CGFloat, green: CGFloat, blue: CGFloat) -> Image {
        let context = CGContext(
            data: nil, width: 200, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
        return Image(decorative: context.makeImage()!, scale: 1)
    }

    /// Uma capa de mentira para a folha de contato: degradê, um sol e uma faixa. `light` faz uma capa clara, com fundo de papel.
    private static func artwork(light: Bool) -> Image {
        let context = CGContext(
            data: nil, width: 400, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors =
            light
            ? [CGColor(red: 0.97, green: 0.95, blue: 0.9, alpha: 1), CGColor(red: 0.93, green: 0.9, blue: 0.84, alpha: 1)]
            : [CGColor(red: 0.95, green: 0.55, blue: 0.2, alpha: 1), CGColor(red: 0.35, green: 0.12, blue: 0.45, alpha: 1)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 600), end: CGPoint(x: 0, y: 0), options: [])
        context.setFillColor(
            light ? CGColor(red: 0.15, green: 0.15, blue: 0.2, alpha: 1) : CGColor(red: 1, green: 0.9, blue: 0.6, alpha: 1))
        context.fillEllipse(in: CGRect(x: 110, y: 280, width: 180, height: 180))
        context.setFillColor(
            light ? CGColor(red: 0.8, green: 0.25, blue: 0.2, alpha: 1) : CGColor(red: 0.1, green: 0.05, blue: 0.2, alpha: 0.6))
        context.fill(CGRect(x: 0, y: 90, width: 400, height: 70))
        return Image(decorative: context.makeImage()!, scale: 1)
    }

    private func render(_ view: some View, scale: CGFloat = 2) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return try #require(renderer.cgImage)
    }

    @Test("a capa mede 150 x 225 pt")
    func size() throws {
        let image = try render(BookCoverView(title: "Dom Casmurro", author: "Machado de Assis"))
        #expect(image.width == 300 && image.height == 450)
    }

    @Test("a imagem cobre o tecido e a lombada é um vinco um pouco mais escuro que o resto da capa")
    func layers() throws {
        let size = CGSize(width: 150, height: 225)
        let fabric = try RenderedPixel.read(BookCoverView(title: "X", author: nil), size: size, at: CGPoint(x: 60, y: 150))
        let covered = try RenderedPixel.read(
            BookCoverView(title: "X", author: nil, cover: Self.solid(red: 1, green: 0, blue: 0)), size: size, at: CGPoint(x: 60, y: 150))
        #expect(covered.red > 0.9 && covered.green < 0.1 && covered.blue < 0.1, "\(covered)")
        #expect(abs(covered.red - fabric.red) + abs(covered.green - fabric.green) > 0.2, "\(fabric) \(covered)")

        let spine = try RenderedPixel.read(
            BookCoverView(title: "X", author: nil, cover: Self.solid(red: 1, green: 0, blue: 0)), size: size, at: CGPoint(x: 1, y: 110))
        #expect(spine.red < covered.red - 0.05, "\(spine) \(covered)")
    }

    @Test("a sombra da lombada é um vinco: opacidade máxima 0,18 no claro e 0,28 no escuro")
    func spineOpacityCeiling() {
        #expect(BookCoverView.spineOpacity(isDark: false) <= 0.18)
        #expect(BookCoverView.spineOpacity(isDark: true) <= 0.28)
    }

    @Test("a lombada não cobre a capa: escurece pouco na borda e a arte volta ao normal antes de 6 % da largura")
    func spineStaysThin() throws {
        let size = CGSize(width: 150, height: 225)
        let red = Self.solid(red: 1, green: 0, blue: 0)
        for (scheme, floor) in [(ColorScheme.light, 0.80), (ColorScheme.dark, 0.72)] {
            let edge = try RenderedPixel.read(
                BookCoverView(title: "X", author: nil, cover: red).environment(\.colorScheme, scheme),
                size: size, at: CGPoint(x: 1, y: 110))
            #expect(edge.red > floor, "\(scheme): o ponto mais escuro da lombada não passa de \(1 - floor) de preto: \(edge)")
            // 10 pt = 6,7 % de 150: já é capa, sem sombra nenhuma.
            let inside = try RenderedPixel.read(
                BookCoverView(title: "X", author: nil, cover: red).environment(\.colorScheme, scheme),
                size: size, at: CGPoint(x: 10, y: 110))
            #expect(inside.red > 0.97, "\(scheme): \(inside)")
        }
    }

    @Test("a borda de páginas aparece à direita, clara, fora da capa")
    func pagesEdge() throws {
        // Em 300 pt de largura a tira de páginas tem 6 pt; o fio do meio fica em 297.
        let size = CGSize(width: 300, height: 450)
        let pixel = try RenderedPixel.read(
            BookCoverView(title: "X", author: nil, cover: Self.solid(red: 0.1, green: 0.1, blue: 0.5), width: 300, showsShadow: false)
                .environment(\.colorScheme, .light),
            size: size, at: CGPoint(x: 295, y: 225))
        #expect(pixel.red > 0.85 && pixel.green > 0.85 && pixel.blue > 0.8, "\(pixel)")
    }

    /// Folha de contato dos dois modos, anexada ao resultado do teste (a sandbox do app não deixa gravar em outra pasta): com
    /// imagem, sem imagem (tecido), capa clara, pequenas e título longo.
    @Test("renderiza a folha de contato clara e escura")
    func contactSheets() throws {
        for dark in [false, true] {
            let sheet = HStack(alignment: .top, spacing: 28) {
                BookCoverView(title: "Dom Casmurro", author: "Machado de Assis", cover: Self.artwork(light: false))
                BookCoverView(title: "Dom Casmurro", author: "Machado de Assis")
                BookCoverView(title: "Claro", author: "Capa de papel", cover: Self.artwork(light: true))
                VStack(spacing: 20) {
                    BookCoverView(title: "Memórias Póstumas de Brás Cubas", author: "Machado de Assis", width: 75)
                    BookCoverView(title: "Dom Casmurro", author: "Machado de Assis", cover: Self.artwork(light: false), width: 75)
                }
                BookCoverView(title: FakeBookSearch.samples[2].title, author: nil, width: 112)
                VStack(spacing: 14) {
                    BookCoverView(title: "Dom", author: "Machado", width: 34, showsShadow: false)
                    BookCoverView(title: "Dom", author: "Machado", cover: Self.artwork(light: false), width: 34, showsShadow: false)
                }
            }
            .padding(32)
            .background(dark ? Color(white: 0.12) : Color(white: 0.94))
            .environment(\.colorScheme, dark ? .dark : .light)
            let image = try render(sheet, scale: 2)
            #expect(image.width > 800)
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
            Attachment.record(data as Data, named: dark ? "capa-dura-escuro.png" : "capa-dura-claro.png")
        }
    }
}
