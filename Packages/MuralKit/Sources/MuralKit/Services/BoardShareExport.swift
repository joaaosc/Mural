import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Para quem e para que o pacote de um mural é montado.
public enum BoardExportProfile: Sendable, Equatable {
    /// O pacote completo de sempre: é o que a cópia do iCloud Drive e o backup usam, sem nenhuma limpeza.
    case mirror
    /// Cópia privada para enviar a outras pessoas: sem dados do Mac de origem (vínculos, origem dos downloads, números de série,
    /// posição de leitura) e com as imagens das prévias. `includeLocation` mantém a localização de fotos e vídeos.
    case share(includeLocation: Bool)
}

/// Deixa a pasta de passagem de um pacote pronta para ser enviada a outras pessoas.
///
/// Só mexe na pasta de passagem montada em `Transfers/`: os arquivos dali são clones do mural interno, e trocar o clone por um
/// arquivo novo (ou tirar os atributos dele) não altera o original. Nada aqui lê ou grava no mural interno além de copiar as
/// imagens das prévias.
struct BoardShareExporter {
    /// Grava em `destination` uma cópia de `source` sem os metadados de localização, no mesmo contêiner.
    typealias VideoSanitizer = @Sendable (_ source: URL, _ destination: URL, _ fileType: AVFileType) async throws -> Void

    let includeLocation: Bool
    let previewsDirectory: URL?
    let sanitizeVideo: VideoSanitizer
    let now: Date

    func apply(to staging: URL) async throws {
        let manifestURL = staging.appendingPathComponent("manifest.json")
        let boardURL = staging.appendingPathComponent("board.json")
        let workspaceURL = staging.appendingPathComponent("view-state.json")
        var manifest = try Self.decode(BoardManifest.self, at: manifestURL)
        var board = try Self.decode(Board.self, at: boardURL)
        let workspace = try Self.decode(BoardWorkspaceState.self, at: workspaceURL)

        let sizes = try await cleanMedia(in: staging.appendingPathComponent("Items", isDirectory: true), board: board)
        let embedded = try embedPreviews(of: board, into: staging.appendingPathComponent("Previews", isDirectory: true))

        board.items = try board.items.map { try Self.sharedItem($0, embedded: embedded, sizes: sizes, now: now) }
        board.formatVersion = board.requiredFormatVersion
        manifest.previewsIncluded = embedded.isEmpty ? nil : true
        // A cópia para outras pessoas é um mural novo: com o id do original, abri-la neste Mac abriria o original no lugar dela.
        manifest.id = BoardID()
        // Só o enquadramento e a revisão: caminho aberto, filtro, posição de leitura, trechos abertos e tema próprio são de quem
        // usava o mural; o tema é descartado na cópia compartilhada, e quem a abre vê o padrão do app dele.
        let reducedWorkspace = BoardWorkspaceState(
            schemaVersion: workspace.schemaVersion, contentRevision: workspace.contentRevision, canvas: workspace.canvas)

        try Self.encode(manifest).write(to: manifestURL, options: .atomic)
        try Self.encode(board).write(to: boardURL, options: .atomic)
        try Self.encode(reducedWorkspace).write(to: workspaceURL, options: .atomic)
    }

    // MARK: Cartões

    /// O cartão como vai na cópia: sem as partes locais, sem vínculo com o Lembretes, sem credenciais ou rastreamento no endereço, e com as
    /// prévias que foram embutidas de volta.
    static func sharedItem(_ item: BoardItem, embedded: Set<String>, sizes: [String: Int], now: Date) throws -> BoardItem {
        var copy = SharedFieldPolicy.shared(item)
        if var reminder = copy.reminder {
            reminder.identifier = ""
            reminder.externalIdentifier = nil
            reminder.url = reminder.url.flatMap(Self.sanitizedOptionalURL)
            copy.reminder = reminder
        }
        // O evento do cartão de app também vai sem vínculo com o Calendário de quem exporta.
        if var appLink = copy.appLink {
            appLink.event?.identifier = ""
            appLink.event?.externalIdentifier = nil
            if let sanitized = Self.sanitizedOptionalURL(appLink.url) { appLink.url = sanitized }
            copy.appLink = appLink
        }
        if var music = copy.music {
            music.url = music.url.flatMap(Self.sanitizedOptionalURL)
            copy.music = music
        }
        if let shared = copy.link, let original = item.link {
            var link = try sharedLink(shared)
            link.previewImageFile = original.previewImageFile.flatMap { embedded.contains($0) ? $0 : nil }
            link.iconFile = original.iconFile.flatMap { embedded.contains($0) ? $0 : nil }
            if link.previewImageFile != nil || link.iconFile != nil {
                if case .ready = original.preview { link.preview = original.preview } else { link.preview = .ready(fetchedAt: now) }
            }
            copy.link = link
        }
        // Cartões embutidos numa nota seguem a mesma limpeza, mas sem arquivos de prévia (`SharedFieldPolicy.shared` já os tirou).
        if let attachments = copy.attachments, attachments.contains(where: \.isCard) {
            copy.attachments = try attachments.map { attachment in
                var attachment = attachment
                switch attachment.card {
                case .reminder(var reminder)?:
                    reminder.identifier = ""
                    reminder.externalIdentifier = nil
                    reminder.url = reminder.url.flatMap(Self.sanitizedOptionalURL)
                    attachment.card = .reminder(reminder)
                case .link(let link)?:
                    attachment.card = .link(try sharedLink(link))
                case .music(var music)?:
                    music.url = music.url.flatMap(Self.sanitizedOptionalURL)
                    attachment.card = .music(music)
                case .contact?, nil:
                    break
                }
                return attachment
            }
        }
        if let name = copy.fileName, let size = sizes[name], var metadata = copy.imageMetadata, metadata.fileSizeBytes != size {
            metadata.fileSizeBytes = size
            copy.imageMetadata = metadata
        }
        return copy
    }

    private static func sanitizedOptionalURL(_ url: URL) -> URL? {
        WebLink.isWeb(url) ? WebLink.removingCredentials(from: url) : url
    }

    private static func sharedLink(_ link: LinkInfo) throws -> LinkInfo {
        guard let url = WebLink.removingCredentials(from: link.url) else {
            throw BoardPortablePackageError.invalidBoard("Endereço de cartão de link inválido.")
        }
        var copy = link
        copy.url = WebLink.removingTrackingParameters(from: url)
        copy.remoteImageURL = link.remoteImageURL.flatMap(WebLink.removingCredentials(from:))
        return copy
    }

    // MARK: Mídia

    /// Limpa cada arquivo de `Items/` e devolve o tamanho final de cada um. Imagens perdem o dono da câmera e os números de série
    /// (e o GPS, sem `includeLocation`); vídeos e áudios MPEG-4 perdem a localização, sem `includeLocation`; todos perdem os atributos estendidos
    /// (origem do download, etiquetas do Finder) e ganham datas novas.
    private func cleanMedia(in items: URL, board: Board) async throws -> [String: Int] {
        let titles = Self.titlesByFile(board)
        var sizes: [String: Int] = [:]
        let names = try FileManager.default.contentsOfDirectory(atPath: items.path).filter { !$0.hasPrefix(".") }.sorted()
        for name in names {
            let url = items.appendingPathComponent(name)
            try await Self.scrubMedia(at: url, title: titles[name] ?? name, includeLocation: includeLocation, sanitizeVideo: sanitizeVideo)
            try Self.stripFileTraces(at: url, now: now)
            sizes[name] = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int
        }
        return sizes
    }

    /// Limpa um arquivo de mídia no lugar, pelo tipo. É também a limpeza dos arquivos que sobem ao iCloud (`MediaPrivacyScrubber`).
    static func scrubMedia(at url: URL, title: String, includeLocation: Bool, sanitizeVideo: VideoSanitizer) async throws {
        switch ContentClassifier.kind(forFileAt: url) {
        case .image:
            do {
                _ = try ImagePrivacyScrubber.scrub(url, includeLocation: includeLocation)
            } catch {
                throw BoardLibraryError.imageMetadataNotRemoved(title)
            }
        case .video where !includeLocation:
            try await scrubVideo(at: url, title: title, sanitizeVideo: sanitizeVideo)
        // Áudio em contêiner MPEG-4 pode levar localização: mesma regravação do vídeo. Os demais (mp3, wav, aiff, flac, aac cru)
        // são copiados como estão: a exportação passthrough recusa esses contêineres e eles não carregam localização por padrão.
        case .audio where !includeLocation && ["m4a", "m4b", "mp4"].contains(url.pathExtension.lowercased()):
            try await scrubVideo(at: url, title: title, sanitizeVideo: sanitizeVideo)
        default:
            break
        }
    }

    /// Regrava o vídeo sem a localização, sem recomprimir. Se não der, a exportação inteira para: a cópia não sai com a localização
    /// que a pessoa não quis mandar.
    private static func scrubVideo(at url: URL, title: String, sanitizeVideo: VideoSanitizer) async throws {
        let ext = url.pathExtension.lowercased()
        let fileType: AVFileType
        if ext == "m4b" {
            // `UTType(filenameExtension: "m4b")` devolve `com.apple.protected-mpeg-4-audio-b`, recusado pelo passthrough;
            // o contêiner de áudio MPEG-4 é o mesmo `.m4a`.
            fileType = .m4a
        } else if let type = UTType(filenameExtension: ext) {
            fileType = AVFileType(rawValue: type.identifier)
        } else {
            throw BoardLibraryError.videoLocationNotRemoved(title)
        }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".share-\(UUID().uuidString).\(url.pathExtension)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try await sanitizeVideo(url, temporary, fileType)
            guard Self.hasContent(temporary) else { throw BoardLibraryError.videoLocationNotRemoved(title) }
            // O filtro de compartilhamento pode deixar passar caixas de localização de alguns contêineres (MP4, M4V): confere relendo.
            guard try await !Self.hasLocationMetadata(temporary) else { throw BoardLibraryError.videoLocationNotRemoved(title) }
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        } catch {
            throw BoardLibraryError.videoLocationNotRemoved(title)
        }
    }

    /// A implementação de verdade: exportação sem recompressão e sem os metadados que não devem ser compartilhados.
    static func sanitizeVideoForSharing(source: URL, destination: URL, fileType: AVFileType) async throws {
        let asset = AVURLAsset(
            url: source, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
            session.supportedFileTypes.contains(fileType)
        else { throw CocoaError(.fileWriteUnsupportedScheme) }
        session.metadataItemFilter = .forSharing()
        try await session.export(to: destination, as: fileType)
    }

    /// Se o vídeo ainda tem algum metadado de localização, em qualquer formato (QuickTime, dados do usuário, ISO): identificador com
    /// "location", `©xyz` ou `loci`. Arquivo que não pode ser lido lança, e quem chama trata como localização não removida.
    static func hasLocationMetadata(_ url: URL) async throws -> Bool {
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        var items = try await asset.load(.metadata)
        for format in try await asset.load(.availableMetadataFormats) { items += try await asset.loadMetadata(for: format) }
        return items.contains { item in
            guard let identifier = item.identifier?.rawValue.lowercased() else { return false }
            return identifier.contains("location") || identifier.contains("xyz") || identifier.contains("loci")
        }
    }

    private static func hasContent(_ url: URL) -> Bool {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) > 0
    }

    /// Nome do arquivo em `Items/` → título do cartão a que ele pertence (o do anexo é o da nota).
    private static func titlesByFile(_ board: Board) -> [String: String] {
        var titles: [String: String] = [:]
        for item in board.items {
            for name in item.assetFileNames where titles[name] == nil { titles[name] = item.title }
        }
        return titles
    }

    // MARK: Prévias

    /// Copia para `directory` os arquivos de prévia dos links que os cartões citam e que existem na pasta de prévias e cabem numa
    /// cópia. Devolve os nomes copiados; sem nenhum, a pasta nem é criada.
    private func embedPreviews(of board: Board, into directory: URL) throws -> Set<String> {
        guard let previewsDirectory else { return [] }
        let files = LinkPreviewFiles(directory: previewsDirectory)
        var embedded = Set<String>()
        for item in board.items {
            // A capa do Apple Music não vai: é conteúdo do MusicKit; quem abre a cópia a busca sozinho.
            for name in [item.link?.previewImageFile, item.link?.iconFile].compactMap({ $0 }) {
                guard !embedded.contains(name), let source = files.existingURL(for: name), LinkPreviewFiles.isEmbeddable(at: source)
                else { continue }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let target = directory.appendingPathComponent(name)
                try FileManager.default.copyItem(at: source, to: target)
                try Self.stripFileTraces(at: target, now: now)
                embedded.insert(name)
            }
        }
        return embedded
    }

    // MARK: Rastros do arquivo

    /// Tira atributos de origem e etiquetas sem alterar a quarentena do sistema. Põe as datas de criação e de
    /// modificação na hora da exportação. Não segue atalhos.
    static func stripFileTraces(at url: URL, now: Date) throws {
        try removeExtendedAttributes(at: url)
        try FileManager.default.setAttributes([.creationDate: now, .modificationDate: now], ofItemAtPath: url.path)
    }

    static func removeExtendedAttributes(at url: URL) throws {
        let path = url.path
        let length = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        if length < 0 {
            // Volume sem atributos estendidos: não há o que tirar.
            if errno == ENOTSUP { return }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard length > 0 else { return }
        var buffer = [CChar](repeating: 0, count: length)
        let read = listxattr(path, &buffer, length, XATTR_NOFOLLOW)
        guard read >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let names = buffer.prefix(read).split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        for name in names {
            // O sandbox protege a quarentena até em arquivos novos da própria exportação.
            guard name != "com.apple.quarantine", removexattr(path, name, XATTR_NOFOLLOW) != 0 else { continue }
            // O sistema protege alguns atributos (como `com.apple.provenance`); os outros que falharem param a exportação.
            if errno == ENOATTR || (errno == EPERM && name.hasPrefix("com.apple.provenance")) { continue }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    // MARK: JSON

    /// Mesma configuração do repositório: datas como segundos desde a data de referência, chaves ordenadas.
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }

    private static func decode<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            return Date(timeIntervalSinceReferenceDate: try container.decode(Double.self))
        }
        return try decoder.decode(type, from: Data(contentsOf: url))
    }
}

/// A limpeza da cópia para outras pessoas sem a localização, para quem fica fora deste módulo: todo arquivo que sobe ao iCloud passa
/// por ela (`MuralSync`), porque um mural pode ser compartilhado a qualquer momento e o que já subiu iria junto.
public enum MediaPrivacyScrubber {
    /// Se o arquivo tem localização que o sistema lê: o GPS de uma imagem, o metadado de localização de um vídeo ou áudio. Arquivo
    /// que o sistema não lê (vídeo .mkv, imagem estragada) conta como sem localização: sem leitor não há como achá-la nem tirá-la,
    /// e barrá-lo deixaria o arquivo fora do iCloud para sempre.
    @concurrent
    public static func hasLocation(_ url: URL) async -> Bool {
        switch ContentClassifier.kind(forFileAt: url) {
        case .image:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
            return ImagePrivacyScrubber.hasGPS(in: source)
        case .video, .audio:
            return (try? await BoardShareExporter.hasLocationMetadata(url)) ?? false
        default:
            return false
        }
    }

    /// Regrava no lugar o arquivo sem a localização (imagens também sem o dono da câmera e os números de série); vídeos e áudios
    /// MPEG-4 sem recomprimir. Confere relendo.
    /// - Throws: `BoardLibraryError.imageMetadataNotRemoved` ou `.videoLocationNotRemoved` se a localização continua (formato que
    ///   o sistema não regrava, como RAW ou .avi): quem chama não deve usar o arquivo.
    @concurrent
    public static func removeLocation(fromFileAt url: URL) async throws {
        let name = url.lastPathComponent
        if ContentClassifier.kind(forFileAt: url) == .image {
            // A regra do iCloud é só a localização: número de série que o ImageIO não consegue tirar não barra a imagem.
            do {
                _ = try ImagePrivacyScrubber.scrub(url, includeLocation: false, acceptsIdentifiers: true)
            } catch {
                throw BoardLibraryError.imageMetadataNotRemoved(name)
            }
        } else {
            try await BoardShareExporter.scrubMedia(
                at: url, title: name, includeLocation: false, sanitizeVideo: BoardShareExporter.sanitizeVideoForSharing)
        }
        // Áudio fora do MPEG-4 (mp3, wav) não é regravado: se tinha localização, ela ficou.
        guard await !hasLocation(url) else { throw BoardLibraryError.videoLocationNotRemoved(name) }
    }
}

/// Tira de uma imagem o dono da câmera, os números de série do corpo e da lente e, sem `includeLocation`, o GPS.
enum ImagePrivacyScrubber {
    struct Failure: Error {}

    /// Caminhos dos campos no XMP/EXIF (`CGImageMetadata`) que identificam o aparelho ou a pessoa.
    private static let identifyingPaths = [
        "exif:CameraOwnerName", "exifEX:CameraOwnerName", "exifEX:BodySerialNumber", "exifEX:LensSerialNumber",
        "aux:SerialNumber", "aux:LensSerialNumber", "aux:OwnerName",
    ]
    private static var exifKeys: [CFString] {
        [kCGImagePropertyExifCameraOwnerName, kCGImagePropertyExifBodySerialNumber, kCGImagePropertyExifLensSerialNumber]
    }
    private static var auxKeys: [CFString] {
        [kCGImagePropertyExifAuxSerialNumber, kCGImagePropertyExifAuxLensSerialNumber, kCGImagePropertyExifAuxOwnerName]
    }

    /// Regrava a imagem sem os dados e devolve `true`; sem nada para tirar (ou se o ImageIO não lê o arquivo), deixa como está.
    ///
    /// Tenta primeiro copiar sem recomprimir (`CGImageDestinationCopyImageSource`), que só funciona em alguns formatos e em alguns
    /// deixa o dado para trás; a confirmação relê o resultado. Sem sucesso, regrava quadro a quadro no mesmo tipo. Se nenhum dos
    /// dois tirar tudo, lança `Failure` e o arquivo original não muda.
    /// - Parameters:
    ///   - allowsLosslessCopy: `false` pula a cópia sem recompressão (usado para exercitar a regravação).
    ///   - acceptsIdentifiers: `true` aceita o resultado sem GPS mesmo que um dado de identificação tenha ficado (o iCloud só exige
    ///     tirar a localização).
    @discardableResult
    static func scrub(
        _ url: URL, includeLocation: Bool, allowsLosslessCopy: Bool = true, acceptsIdentifiers: Bool = false
    ) throws -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source),
            CGImageSourceGetCount(source) > 0, hasLeftovers(in: source, includeLocation: includeLocation)
        else { return false }
        let frames = CGImageSourceGetCount(source)
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".share-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }

        func isClean(_ candidate: URL) -> Bool {
            guard let result = CGImageSourceCreateWithURL(candidate as CFURL, nil), CGImageSourceGetType(result) == type,
                CGImageSourceGetCount(result) == frames
            else { return false }
            return acceptsIdentifiers ? !hasGPS(in: result) : !hasLeftovers(in: result, includeLocation: includeLocation)
        }
        func install() throws {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        }

        if allowsLosslessCopy, copyLosslessly(source, type: type, to: temporary, includeLocation: includeLocation), isClean(temporary) {
            try install()
            return true
        }
        try? FileManager.default.removeItem(at: temporary)
        if rewrite(source, type: type, frames: frames, to: temporary, includeLocation: includeLocation), isClean(temporary) {
            try install()
            return true
        }
        throw Failure()
    }

    /// Algum quadro tem GPS?
    static func hasGPS(in source: CGImageSource) -> Bool {
        (0..<CGImageSourceGetCount(source)).contains { index in
            (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] != nil
        }
    }

    /// Há algo a tirar em algum quadro?
    static func hasLeftovers(in source: CGImageSource, includeLocation: Bool) -> Bool {
        for index in 0..<CGImageSourceGetCount(source) {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { continue }
            if !includeLocation, properties[kCGImagePropertyGPSDictionary] != nil { return true }
            if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any], exifKeys.contains(where: { exif[$0] != nil }) {
                return true
            }
            if let aux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any], auxKeys.contains(where: { aux[$0] != nil }) {
                return true
            }
        }
        return false
    }

    private static func copyLosslessly(_ source: CGImageSource, type: CFString, to url: URL, includeLocation: Bool) -> Bool {
        guard let original = CGImageSourceCopyMetadataAtIndex(source, 0, nil), let metadata = CGImageMetadataCreateMutableCopy(original),
            let destination = CGImageDestinationCreateWithURL(url as CFURL, type, 1, nil)
        else { return false }
        for path in identifyingPaths { CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString) }
        let options: [CFString: Any] = [kCGImageDestinationMetadata: metadata, kCGImageMetadataShouldExcludeGPS: !includeLocation]
        return CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil)
    }

    /// Regrava cada quadro no mesmo tipo; `kCFNull` numa propriedade a remove em vez de herdá-la da origem.
    private static func rewrite(_ source: CGImageSource, type: CFString, frames: Int, to url: URL, includeLocation: Bool) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type, frames, nil) else { return false }
        for index in 0..<frames {
            var properties = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
            if !includeLocation, properties[kCGImagePropertyGPSDictionary] != nil { properties[kCGImagePropertyGPSDictionary] = kCFNull }
            if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                for key in exifKeys where exif[key] != nil { exif[key] = kCFNull }
                properties[kCGImagePropertyExifDictionary] = exif
            }
            if var aux = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] {
                for key in auxKeys where aux[key] != nil { aux[key] = kCFNull }
                properties[kCGImagePropertyExifAuxDictionary] = aux
            }
            CGImageDestinationAddImageFromSource(destination, source, index, properties as CFDictionary)
        }
        return CGImageDestinationFinalize(destination)
    }
}
