import CoreGraphics
import Darwin
import Foundation
import ImageIO
import MuralKit
import UniformTypeIdentifiers

nonisolated enum EditorMarkdownImage {
    enum Failure: Error, Equatable {
        case invalidImage
        case tooLarge
        case unsupportedSequence
    }

    private static let maximumPixels = 40_000_000
    private static let maximumSequencePixels = 120_000_000
    private static let maximumFrames = 1_000
    private static var readOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }

    static func encode(
        _ source: NoteImagePaste.Source, maxPixelWidth: Int?, budget: Int
    ) throws -> (data: Data, fileExtension: String) {
        let limit = min(budget, TextEditorDraft.maximumImageBytes)
        guard limit > 0 else { throw Failure.tooLarge }
        guard maxPixelWidth.map({ $0 > 0 }) ?? true else { throw Failure.invalidImage }

        let data: Data
        switch source {
        case .file(let url):
            data = try readFile(url, limit: limit)
        case .data(let bytes, _), .needsPNGConversion(let bytes):
            data = bytes
        }
        guard data.count <= limit else { throw Failure.tooLarge }
        guard !data.isEmpty,
            let image = CGImageSourceCreateWithData(data as CFData, readOptions),
            let identifier = CGImageSourceGetType(image), let type = UTType(identifier as String), type.conforms(to: .image),
            CGImageSourceGetStatus(image) == .statusComplete
        else { throw Failure.invalidImage }

        let count = CGImageSourceGetCount(image)
        guard count > 0 else { throw Failure.invalidImage }
        guard count <= maximumFrames else { throw Failure.tooLarge }
        let fileExtension = type.preferredFilenameExtension?.lowercased()
        let allowedExtension = fileExtension.flatMap {
            NoteImageMarkup.isAttachmentName("00000000-0000-0000-0000-000000000000.\($0)") ? $0 : nil
        }

        var sequencePixels = 0
        var displayWidth = 0
        var displayHeight = 0
        let primaryIndex = CGImageSourceGetPrimaryImageIndex(image)
        guard primaryIndex < count else { throw Failure.invalidImage }
        for index in 0..<count {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(image, index, nil) as? [CFString: Any],
                let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
                width > 0, height > 0
            else { throw Failure.invalidImage }
            guard width <= maximumPixels / height else { throw Failure.tooLarge }
            sequencePixels += width * height
            guard sequencePixels <= maximumSequencePixels else { throw Failure.tooLarge }
            if index == primaryIndex {
                let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
                let sideways = (5...8).contains(orientation)
                displayWidth = sideways ? height : width
                displayHeight = sideways ? width : height
            }
        }

        let widthLimit = min(maxPixelWidth ?? displayWidth, displayWidth)
        if let allowedExtension, count > 1 || widthLimit == displayWidth {
            for index in 0..<count {
                guard thumbnail(image, index: index, maxSide: 32) != nil else { throw Failure.invalidImage }
            }
            return (data, allowedExtension)
        }
        guard count == 1 else { throw Failure.unsupportedSequence }

        // O ImageIO limita o lado maior. Calculamos esse limite a partir da largura já orientada.
        let longestSide = max(displayWidth, displayHeight) * widthLimit / displayWidth
        guard let thumbnail = thumbnail(image, index: primaryIndex, maxSide: longestSide),
            thumbnail.width <= widthLimit, thumbnail.height <= displayHeight
        else { throw Failure.invalidImage }
        return (try encodePNG(thumbnail, limit: limit), "png")
    }

    private static func thumbnail(_ source: CGImageSource, index: Int, maxSide: Int) -> CGImage? {
        let result = CGImageSourceCreateThumbnailAtIndex(
            source, index,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        return CGImageSourceGetStatusAtIndex(source, index) == .statusComplete ? result : nil
    }

    private static func readFile(_ url: URL, limit: Int) throws -> Data {
        guard url.isFileURL else { throw Failure.invalidImage }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 as CInt }
            return open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard descriptor >= 0 else { throw Failure.invalidImage }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 0 else {
            throw Failure.invalidImage
        }
        guard info.st_size <= limit else { throw Failure.tooLarge }
        // O arquivo pode crescer depois de fstat. Leia no máximo um byte além do limite.
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw Failure.tooLarge }
        return data
    }

    private final class PNGOutput {
        let limit: Int
        var data = Data()
        var exceeded = false

        init(limit: Int) {
            self.limit = limit
        }
    }

    private static func encodePNG(_ image: CGImage, limit: Int) throws -> Data {
        let output = PNGOutput(limit: limit)
        var callbacks = CGDataConsumerCallbacks(
            putBytes: { info, bytes, count in
                guard let info else { return 0 }
                let output = Unmanaged<PNGOutput>.fromOpaque(info).takeUnretainedValue()
                guard !output.exceeded, count <= output.limit - output.data.count else {
                    output.exceeded = true
                    return 0
                }
                output.data.append(bytes.assumingMemoryBound(to: UInt8.self), count: count)
                return count
            }, releaseConsumer: nil)
        guard let consumer = CGDataConsumer(info: Unmanaged.passUnretained(output).toOpaque(), cbks: &callbacks),
            let destination = CGImageDestinationCreateWithDataConsumer(consumer, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.invalidImage }
        CGImageDestinationAddImage(destination, image, nil)
        let complete = CGImageDestinationFinalize(destination)
        guard !output.exceeded else { throw Failure.tooLarge }
        guard complete, !output.data.isEmpty else { throw Failure.invalidImage }
        return output.data
    }
}
