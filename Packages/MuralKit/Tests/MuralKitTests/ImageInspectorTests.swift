import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MuralKit

struct ImageInspectorTests {
    @Test("Paleta preserva as cores desenhadas no buffer")
    func extractsKnownColors() throws {
        let image = try makeImage()
        let colors = ImageInspector.palette(from: image, count: 5)
        #expect(colors.count == 2)
        #expect(colors[0].red > 0.99 && colors[0].green > 0.99 && colors[0].blue > 0.99)
        #expect(colors[1].red > 0.99 && colors[1].green < 0.01 && colors[1].blue < 0.01)
    }

    @Test("Contagem não positiva não produz paleta", arguments: [0, -1, Int.min])
    func rejectsInvalidCount(_ count: Int) throws {
        #expect(ImageInspector.palette(from: try makeImage(), count: count).isEmpty)
    }

    @Test("Dimensões de apresentação respeitam a orientação EXIF sem recodificar o JPEG", arguments: 1...8)
    func inspectAppliesExifOrientationToDimensions(orientation: Int) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralImageInspector-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("foto-\(orientation).jpg")
        let destination = try #require(
            CGImageDestinationCreateWithURL(fileURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, try makeImage(width: 40, height: 20),
            [kCGImagePropertyOrientation: orientation] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        let metadata = try #require(ImageInspector.inspect(fileURL))
        let swapsAxes = (5...8).contains(orientation)
        #expect(metadata.pixelWidth == (swapsAxes ? 20 : 40))
        #expect(metadata.pixelHeight == (swapsAxes ? 40 : 20))
    }

    private func makeImage(width: Int = 4, height: Int = 2) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: max(1, width / 2), height: height))
        return try #require(context.makeImage())
    }
}
