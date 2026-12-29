import AppKit
import ImageIO
import MuralKit
import UniformTypeIdentifiers

/// Converte o conteúdo da área de transferência (⌘V) em cartões.
enum PasteboardImporter {
    /// Tipos que habilitam o comando Colar no mural.
    static let acceptedTypes: [UTType] = [.fileURL, .image, .pdf, .plainText, .url]

    /// Tipos aceitos por Arquivos…: qualquer arquivo ou pasta (o que o app não abre vira cartão de referência).
    static let importableTypes: [UTType] = [.item]

    /// O que foi lido da área de transferência. A leitura é feita na hora, porque o
    /// conteúdo pode mudar; cópia, conversão e gravação acontecem fora do Main Actor.
    enum Content: Sendable {
        case files([URL])
        /// Células do Excel ou do Numbers, ou qualquer texto em colunas separadas por tabulação.
        case table(TableImport)
        case data(Data, fileExtension: String, kind: ItemKind, title: String)
        /// Imagem em outro formato (TIFF, JPEG, HEIC, GIF), convertida para PNG ao gravar.
        case imageNeedingConversion(Data)
        /// Endereços da web, um cartão de link cada, com o título, o resumo e a imagem que vieram junto.
        case links([LinkDraft])
        case text(String)
        case nothing
    }

    /// Lê na ordem: arquivos, tabela, PNG, PDF, outra imagem, links, imagem que só o NSImage lê e texto.
    /// Texto só com espaços não conta.
    ///
    /// A tabela vem antes das imagens: o Excel copia as células também como PNG e PDF. Um gráfico dele não traz texto e segue imagem.
    /// A imagem vem antes dos links: “Copiar Imagem” do Safari traz imagem e endereço e continua virando
    /// imagem. Um texto que é só endereço (ou uma lista deles, um por linha) vira link.
    /// A leitura pelo NSImage fica depois dos links porque ele também aceita um endereço e baixaria a página.
    static func read(from pasteboard: NSPasteboard = .general) -> Content {
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL], !urls.isEmpty {
            return .files(urls)
        }
        if let text = pasteboard.string(forType: .string), let table = TableText.pasted(text) {
            return .table(table)
        }
        if let text = pasteboard.string(forType: .string), let table = TableText.markdownTable(text) {
            return .table(TableImport(table: table))
        }
        if let png = pasteboard.data(forType: .png) {
            return .data(png, fileExtension: "png", kind: .image, title: NoteImageMarkup.defaultAlt)
        }
        if let pdf = pasteboard.data(forType: .pdf) {
            return .data(
                pdf, fileExtension: "pdf", kind: .pdf,
                title: String(localized: "PDF colado", comment: "Título padrão de um PDF colado da área de transferência"))
        }
        if let type = pasteboard.availableType(from: convertibleImageTypes), let data = pasteboard.data(forType: type) {
            return .imageNeedingConversion(data)
        }
        let links = LinkPasteboardReader.drafts(from: pasteboard)
        if !links.isEmpty {
            return .links(links)
        }
        // Representação que só o NSImage sabe ler: converte aqui mesmo (caso raro).
        if let png = pngFromAnyImage(on: pasteboard) {
            return .data(png, fileExtension: "png", kind: .image, title: NoteImageMarkup.defaultAlt)
        }
        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text(text)
        }
        return .nothing
    }

    private static let convertibleImageTypes: [NSPasteboard.PasteboardType] = [
        .tiff,
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.heic.identifier),
        NSPasteboard.PasteboardType(UTType.gif.identifier),
    ]

    /// Teto de pixels aceito na conversão para PNG, igual ao carregador de miniaturas e capas.
    nonisolated static let maximumConversionPixels: Int = BookCoverLoader.maximumSourcePixels

    /// Confere se as dimensões cabem no teto de pixels antes de alocar qualquer buffer descomprimido.
    nonisolated static func allowsPixelDimensions(
        width: Double, height: Double, maxPixels: Int = maximumConversionPixels
    ) -> Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0 && width * height <= Double(maxPixels)
    }

    /// Converte uma imagem para PNG fora do Main Actor (ImageIO é seguro entre threads). A foto da câmera chega deitada, com a
    /// orientação anotada à parte; o PNG não leva essa anotação, então os pixels é que são girados.
    @concurrent
    nonisolated static func pngData(from data: Data) async -> Data? {
        guard
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
            allowsPixelDimensions(width: width, height: height)
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let isUpright = orientation == 1
        // Sem tamanho máximo, a "miniatura" tem o tamanho da imagem, já validado contra o teto de pixels acima.
        let turned: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard
            let image = isUpright
                ? CGImageSourceCreateImageAtIndex(source, 0, nil)
                : CGImageSourceCreateThumbnailAtIndex(source, 0, turned as CFDictionary)
        else { return nil }
        return encodePNG(image)
    }

    /// Grava só os pixels do recorte, preservando o alfa, sem importar metadados da foto de origem.
    @concurrent
    nonisolated static func pngData(from image: CGImage) async -> Data? {
        guard !Task.isCancelled, allowsPixelDimensions(width: Double(image.width), height: Double(image.height)) else { return nil }
        return encodePNG(image)
    }

    private nonisolated static func encodePNG(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Qualquer imagem que o sistema saiba ler, convertida para PNG. Exige um tipo de imagem explícito na área de
    /// transferência para impedir que `NSImage(pasteboard:)` baixe um `public.url` remoto.
    private static func pngFromAnyImage(on pasteboard: NSPasteboard) -> Data? {
        guard let tiff = NoteImagePaste.imageRepresentation(on: pasteboard),
            let bitmap = NSBitmapImageRep(data: tiff)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
