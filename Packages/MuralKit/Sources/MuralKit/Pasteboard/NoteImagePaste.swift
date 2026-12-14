import AppKit
import UniformTypeIdentifiers

/// Lê da área de transferência as imagens que podem entrar numa nota (⌘V). Gravar a imagem como anexo é do app
/// (`NoteImagePaste.store`), que sabe converter para PNG.
public enum NoteImagePaste {
    /// De onde vem os bytes de uma imagem a anexar.
    public enum Source: Sendable {
        case file(URL)
        case data(Data, fileExtension: String)
        /// Imagem em outro formato (TIFF etc.), convertida para PNG ao gravar.
        case needsPNGConversion(Data)
    }

    /// Um pedaço do que foi colado, na ordem original.
    public enum Piece: Sendable {
        case text(String)
        case image(Source)
    }

    /// Os tipos que um campo de texto precisa aceitar colar para `read(from:)` ter a vez: arquivos, imagens e texto formatado
    /// com imagens dentro.
    public static let readableTypes: [NSPasteboard.PasteboardType] = [
        .fileURL, .png, .tiff, .rtfd, .init("com.apple.webarchive"), .init("public.jpeg"),
        .init("public.heic"), .init("com.compuserve.gif"),
    ]

    private static let objectReplacement: Character = "\u{FFFC}"
    private static let attachmentExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif"]
    private static let webArchiveType = NSPasteboard.PasteboardType("com.apple.webarchive")

    /// Lê as peças a colar; `nil` quando não há imagem e o colar segue como texto.
    ///
    /// Ordem: arquivos, texto formatado com imagens dentro, dados de imagem.
    public static func read(from pasteboard: NSPasteboard) -> [Piece]? {
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL], !urls.isEmpty {
            let images = urls.filter { ContentClassifier.kind(forFileAt: $0) == .image }
            return images.isEmpty ? nil : images.map { .image(.file($0)) }
        }
        if let attributed = richText(from: pasteboard) {
            let pieces = pieces(from: attributed)
            return pieces.contains { if case .image = $0 { true } else { false } } ? pieces : nil
        }
        if let source = imageSource(from: pasteboard) {
            return [.image(source)]
        }
        return nil
    }

    /// A fonte de uma imagem que chegou como dados: nos formatos que o anexo guarda, como veio; nos outros, convertida para PNG ao
    /// gravar.
    public static func source(data: Data, fileExtension: String) -> Source {
        let name = fileExtension.lowercased()
        guard attachmentExtensions.contains(name) else { return .needsPNGConversion(data) }
        return .data(data, fileExtension: name == "jpeg" ? "jpg" : name)
    }

    // MARK: Leitura

    private static func richText(from pasteboard: NSPasteboard) -> NSAttributedString? {
        for type in [NSPasteboard.PasteboardType.rtfd, .init("NeXT RTFD pasteboard type")] {
            if let data = pasteboard.data(forType: type),
                let text = NSAttributedString(rtfd: data, documentAttributes: nil)
            {
                return text
            }
        }
        if let data = pasteboard.data(forType: webArchiveType),
            let text = try? NSAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.webArchive],
                documentAttributes: nil)
        {
            return text
        }
        return nil
    }

    private static func pieces(from text: NSAttributedString) -> [Piece] {
        var result: [Piece] = []
        var buffer = ""
        func flush() {
            if !buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.append(.text(buffer)) }
            buffer = ""
        }
        let string = text.string as NSString
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            let chunk = string.substring(with: range)
            guard let attachment = value as? NSTextAttachment else {
                buffer += chunk.filter { $0 != objectReplacement }
                return
            }
            buffer += chunk.filter { $0 != objectReplacement }
            if let source = source(of: attachment) {
                flush()
                result.append(.image(source))
            }
        }
        flush()
        return result
    }

    private static func source(of attachment: NSTextAttachment) -> Source? {
        if let wrapper = attachment.fileWrapper, let data = wrapper.regularFileContents {
            let name = wrapper.preferredFilename ?? wrapper.filename ?? ""
            let ext = (name as NSString).pathExtension.lowercased()
            if attachmentExtensions.contains(ext) {
                return .data(data, fileExtension: ext == "jpeg" ? "jpg" : ext)
            }
            if NSImage(data: data) != nil { return .needsPNGConversion(data) }
        }
        if let tiff = attachment.image?.tiffRepresentation { return .needsPNGConversion(tiff) }
        return nil
    }

    private static func imageSource(from pasteboard: NSPasteboard) -> Source? {
        let jpeg = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
        let heic = NSPasteboard.PasteboardType(UTType.heic.identifier)
        let gif = NSPasteboard.PasteboardType(UTType.gif.identifier)
        if let data = pasteboard.data(forType: .png) { return .data(data, fileExtension: "png") }
        if let data = pasteboard.data(forType: jpeg) { return .data(data, fileExtension: "jpg") }
        if let data = pasteboard.data(forType: heic) { return .data(data, fileExtension: "heic") }
        if let data = pasteboard.data(forType: gif) { return .data(data, fileExtension: "gif") }
        if let data = pasteboard.data(forType: .tiff) { return .needsPNGConversion(data) }
        // Evita que `NSImage(pasteboard:)` resolva um `public.url` da área de transferência pela rede.
        return imageRepresentation(on: pasteboard).map(Source.needsPNGConversion)
    }

    /// Decodifica apenas os bytes de um tipo de imagem, mesmo se o mesmo item também anunciar um endereço.
    public static func imageRepresentation(on pasteboard: NSPasteboard) -> Data? {
        for type in pasteboard.types ?? [] where UTType(type.rawValue)?.conforms(to: .image) == true {
            if let data = pasteboard.data(forType: type), let tiff = NSImage(data: data)?.tiffRepresentation {
                return tiff
            }
        }
        return nil
    }
}
