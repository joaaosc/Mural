import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct ImageTextExtractor: Sendable {
    static let maxFileBytes = 50 * 1_024 * 1_024
    static let maxPixelCount = 100_000_000
    static let maxImageSide = 1_600
    static let maxTextBytes = 16 * 1_024

    private static let appLanguages = ["pt-BR", "en-US", "es-ES", "de-DE", "fr-FR"]
    private static let configurationVersion = "1|revision3|accurate"

    enum ExtractionError: Error {
        case unavailableFile, fileChanged, invalidImage, unavailableLanguages
    }

    public struct Stamp: Equatable, Sendable {
        fileprivate let size: Int
        private let device: dev_t
        private let inode: ino_t
        private let modifiedSeconds: Int
        private let modifiedNanoseconds: Int
        private let changedSeconds: Int
        private let changedNanoseconds: Int

        /// `nil` para o que não se lê daqui: não é um arquivo comum, está só no iCloud, está vazio ou é grande demais.
        fileprivate init?(_ info: stat) {
            guard (info.st_mode & S_IFMT) == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0,
                (1...ImageTextExtractor.maxFileBytes).contains(Int(info.st_size))
            else { return nil }
            size = Int(info.st_size)
            device = info.st_dev
            inode = info.st_ino
            modifiedSeconds = info.st_mtimespec.tv_sec
            modifiedNanoseconds = info.st_mtimespec.tv_nsec
            changedSeconds = info.st_ctimespec.tv_sec
            changedNanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    struct Source: Sendable {
        let key: ImageTextCache.Key
        let stamp: Stamp
        fileprivate let fileURL: URL
        fileprivate let fileName: String

        func isCurrent() -> Bool {
            ImageTextExtractor.stamp(fileURL: fileURL, fileName: fileName) == stamp
        }
    }

    private let languages: [Locale.Language]
    private let recognizeImage: @Sendable (CGImage) async throws -> [String]

    public init(preferredLanguage: String? = nil) {
        let languages = Self.selectLanguages(Self.request().supportedRecognitionLanguages, preferred: preferredLanguage)
        self.languages = languages
        recognizeImage = { image in
            var request = Self.request()
            request.recognitionLanguages = languages
            let observations = try await request.perform(on: image, orientation: .up)
            return observations.compactMap { $0.topCandidates(1).first?.string }
        }
    }

    public init(
        preferredLanguage: String? = nil,
        supportedLanguages: [String],
        recognize: @escaping @Sendable (CGImage) async throws -> [String]
    ) {
        languages = Self.selectLanguages(supportedLanguages.map { Locale.Language(identifier: $0) }, preferred: preferredLanguage)
        recognizeImage = recognize
    }

    private static func request() -> RecognizeTextRequest {
        var request = RecognizeTextRequest(.revision3)
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        return request
    }

    static func selectLanguages(_ supported: [Locale.Language], preferred: String?) -> [Locale.Language] {
        let preferredCode = preferred.flatMap { Locale.Language(identifier: $0).languageCode }
        let wanted = appLanguages.map { Locale.Language(identifier: $0) }
        var result = wanted.compactMap { candidate in
            supported.first { $0.maximalIdentifier == candidate.maximalIdentifier }
        }
        if let preferredCode, let index = result.firstIndex(where: { $0.languageCode == preferredCode }), index != result.startIndex {
            let language = result.remove(at: index)
            result.insert(language, at: result.startIndex)
        }
        return result
    }

    public static func stamp(fileURL: URL, fileName: String) -> Stamp? {
        guard let file = try? openFile(fileURL, fileName: fileName) else { return nil }
        return stamp(file)
    }

    @concurrent
    func prepare(fileURL: URL, fileName: String) async throws -> Source {
        try Task.checkCancellation()
        guard !languages.isEmpty else { throw ExtractionError.unavailableLanguages }
        let file = try Self.openFile(fileURL, fileName: fileName)
        guard let stamp = Self.stamp(file) else { throw ExtractionError.unavailableFile }

        var hash = SHA256()
        var remaining = stamp.size
        while remaining > 0 {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount: min(remaining, 256 * 1_024)), !chunk.isEmpty else {
                throw ExtractionError.fileChanged
            }
            hash.update(data: chunk)
            remaining -= chunk.count
        }
        let key = ImageTextCache.Key(
            digest: hash.finalize(), size: stamp.size, configuration: Self.configurationVersion,
            languages: languages.map(\.maximalIdentifier), maxImageSide: Self.maxImageSide)
        let source = Source(key: key, stamp: stamp, fileURL: fileURL, fileName: fileName)
        guard Self.stamp(file) == stamp, source.isCurrent() else { throw ExtractionError.fileChanged }
        try Task.checkCancellation()
        return source
    }

    @concurrent
    func recognize(_ source: Source) async throws -> DocumentText {
        try Task.checkCancellation()
        let image = try Self.thumbnail(source)
        try Task.checkCancellation()
        let observations = try await recognizeImage(image)
        try Task.checkCancellation()
        guard source.isCurrent() else { throw ExtractionError.fileChanged }
        return Self.documentText(observations)
    }

    private static func thumbnail(_ source: Source) throws -> CGImage {
        let file = try openFile(source.fileURL, fileName: source.fileName)
        guard stamp(file) == source.stamp,
            let data = try file.read(upToCount: source.stamp.size + 1), data.count == source.stamp.size,
            stamp(file) == source.stamp, source.isCurrent()
        else { throw ExtractionError.fileChanged }
        try Task.checkCancellation()

        let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let decoder = CGImageSourceCreateWithData(data as CFData, uncached),
            let identifier = CGImageSourceGetType(decoder), let type = UTType(identifier as String), type.conforms(to: .image),
            let properties = CGImageSourceCopyPropertiesAtIndex(decoder, 0, uncached) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0, width <= maxPixelCount / height
        else { throw ExtractionError.invalidImage }
        try Task.checkCancellation()

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxImageSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(decoder, 0, options as CFDictionary),
            CGImageSourceGetStatusAtIndex(decoder, 0) == .statusComplete
        else { throw ExtractionError.invalidImage }
        return image
    }

    private static func openFile(_ url: URL, fileName: String) throws -> FileHandle {
        let items = url.deletingLastPathComponent()
        guard url.isFileURL, url.lastPathComponent == fileName, items.lastPathComponent == "Items",
            DocumentTextCache.isPlainFileName(fileName)
        else { throw ExtractionError.unavailableFile }
        let package = open(items.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard package >= 0 else { throw ExtractionError.unavailableFile }
        defer { _ = close(package) }
        let directory = openat(package, "Items", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard directory >= 0 else { throw ExtractionError.unavailableFile }
        defer { _ = close(directory) }
        var info = stat()
        guard fstatat(directory, fileName, &info, AT_SYMLINK_NOFOLLOW) == 0, Stamp(info) != nil else {
            throw ExtractionError.unavailableFile
        }
        let fd = openat(directory, fileName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ExtractionError.unavailableFile }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private static func stamp(_ file: FileHandle) -> Stamp? {
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0 else { return nil }
        return Stamp(info)
    }

    private static func documentText(_ observations: [String]) -> DocumentText {
        var text = ""
        var bytes = 0
        var isTruncated = false
        for observation in observations {
            let line = DocumentTextExtractor.collapsingWhitespace(observation)
            guard !line.isEmpty else { continue }
            let separator = text.isEmpty ? "" : " "
            let room = maxTextBytes - bytes - separator.utf8.count
            let count = line.utf8.count
            if count <= room {
                text += separator + line
                bytes += count + separator.utf8.count
                continue
            }
            isTruncated = true
            if room > 0 {
                var available = room
                let prefix = line.prefix { character in
                    available -= character.utf8.count
                    return available >= 0
                }
                if !prefix.isEmpty { text += separator + prefix }
            }
            break
        }
        return DocumentText(
            kind: .image, segments: text.isEmpty ? [] : [.init(index: 0, label: "", text: text)], isTruncated: isTruncated)
    }
}
