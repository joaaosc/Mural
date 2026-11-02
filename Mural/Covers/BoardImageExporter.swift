import CoreGraphics
import ImageIO
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// O mural inteiro em tamanho real: a caixa que envolve os cartões soltos e os textos livres, mais uma margem.
///
/// Parecido com `BoardCoverView`, mas sem reduzir nada: cada cartão é o `CardView` do mural, na posição que tem nele.
/// O tema e a aparência (clara ou escura) são os de quem pediu a imagem. Fica de fora o que o `ImageRenderer` não desenha
/// (vidro e material), como na capa.
struct BoardExportView: View {
    let layout: BoardCoverLayout
    let model: BoardModel
    /// Tamanho da imagem, em pontos: o conteúdo mais a margem dos dois lados.
    let size: CGSize
    let margin: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.canvas
            ForEach(layout.items.indices, id: \.self) { index in
                let item = layout.items[index]
                let itemSize = layout.itemSizes[index]
                let origin = origin(of: item.position)
                CardView(item: item, model: model)
                    .contentScaled(for: item, width: itemSize.width, height: itemSize.height)
                    .frame(width: itemSize.width, height: itemSize.height)
                    .offset(x: origin.x, y: origin.y)
            }
            // Como no mural, os textos livres ficam por cima dos cartões.
            ForEach(layout.freeTexts.indices, id: \.self) { index in
                let freeText = layout.freeTexts[index]
                let origin = origin(of: freeText.position)
                CoverFreeText(text: freeText.text, size: layout.freeTextSizes[index])
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    /// Onde um ponto do mural cai na imagem: o canto do conteúdo vai para a margem.
    private func origin(of point: BoardPoint) -> CGPoint {
        CGPoint(x: point.x - layout.contentOrigin.x + margin, y: point.y - layout.contentOrigin.y + margin)
    }
}

/// Desenha o mural inteiro numa imagem PNG.
enum BoardImageExporter {
    /// Respiro entre o conteúdo e a borda da imagem, em pontos.
    static let margin: CGFloat = 80
    /// Pixels por ponto, quando a imagem cabe no teto.
    static let preferredScale: CGFloat = 2
    /// Maior lado da imagem, em pixels: acima disso a escala diminui (o PNG de um mural enorme não cabe na memória).
    static let maximumPixelSide: CGFloat = 8192
    /// Tamanho da imagem de um mural sem nada, em pontos.
    static let emptySize = CGSize(width: 320, height: 200)

    /// O tamanho da imagem em pontos e a escala usada, para um enquadramento dado.
    static func geometry(for layout: BoardCoverLayout) -> (size: CGSize, scale: CGFloat) {
        guard !layout.isEmpty else { return (emptySize, preferredScale) }
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for (item, size) in zip(layout.items, layout.itemSizes) {
            maxX = max(maxX, item.position.x + size.width)
            maxY = max(maxY, item.position.y + size.height)
        }
        for (text, size) in zip(layout.freeTexts, layout.freeTextSizes) {
            maxX = max(maxX, text.position.x + size.width)
            maxY = max(maxY, text.position.y + size.height)
        }
        let size = CGSize(
            width: (maxX - layout.contentOrigin.x).rounded(.up) + 2 * margin,
            height: (maxY - layout.contentOrigin.y).rounded(.up) + 2 * margin)
        let scale = min(preferredScale, maximumPixelSide / max(size.width, size.height))
        return (size, scale)
    }

    /// Desenha `board` inteiro.
    /// - Parameters:
    ///   - model: o modelo que os cartões consultam (arquivos de `Items/` e conteúdo das pastas). Nada é gravado nele.
    ///   - colorScheme: a aparência de quem pediu; o fundo e o papel dos cartões a seguem.
    /// - Returns: a imagem opaca, ou `nil` se o `ImageRenderer` não gerou nenhuma.
    static func render(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, colorScheme: ColorScheme
    ) async -> CGImage? {
        let layout = BoardCoverLayout.make(
            for: board, coverWidth: 1, coverHeight: 1, maximumItems: Int.max)
        let (size, scale) = geometry(for: layout)
        await BoardCoverRenderer.warm(
            BoardCoverRenderer.thumbnailRequests(for: layout, model: model, linkPreviewFiles: linkPreviewFiles))
        // Sem nada suspenso daqui até o `cgImage`: as miniaturas aquecidas ainda estão no cache.
        let renderer = ImageRenderer(
            content: BoardExportView(layout: layout, model: model, size: size, margin: margin)
                .environment(\.colorScheme, colorScheme)
                .environment(\.linkPreviewFiles, linkPreviewFiles))
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.cgImage
    }

    /// Desenha o mural e grava o PNG numa pasta nova da pasta temporária do contêiner, com o nome pedido.
    /// - Returns: o endereço do PNG; a pasta que o contém é de quem o recebe apagar.
    static func writePNG(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, colorScheme: ColorScheme, name: String
    ) async throws -> URL {
        guard let image = await render(board: board, model: model, linkPreviewFiles: linkPreviewFiles, colorScheme: colorScheme)
        else { throw BoardImageExportError.renderFailed }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png", isDirectory: false)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw BoardImageExportError.writeFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: directory)
            throw BoardImageExportError.writeFailed
        }
        return url
    }
}

enum BoardImageExportError: LocalizedError {
    case renderFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed: "Não foi possível desenhar a imagem do mural."
        case .writeFailed: "Não foi possível gravar a imagem do mural."
        }
    }
}

/// O PNG já gravado na pasta temporária, entregue ao painel de salvar do `fileExporter`.
final class PNGImageDocument: WritableDocument {
    struct Snapshot: Sendable {
        let url: URL
    }

    static let writableContentTypes: [UTType] = [.png]

    private let url: URL
    /// O nome do arquivo gravado, sem a extensão: o que o painel de salvar propõe.
    var suggestedName: String { url.deletingPathExtension().lastPathComponent }

    init(url: URL) {
        self.url = url
    }

    @MainActor
    func snapshot(contentType: UTType) async throws -> sending Snapshot {
        Snapshot(url: url)
    }

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<Snapshot> {
        FileWrapperDocumentWriter(configuration) { snapshot, _ in
            try FileWrapper(url: snapshot.url, options: .immediate)
        }
    }
}

/// Estado do "Exportar como Imagem…" de uma janela: desenha, mostra o painel de salvar e apaga o PNG temporário no fim.
@MainActor
@Observable
final class BoardImageExportController {
    private(set) var document: PNGImageDocument?
    var isExporterPresented = false
    private(set) var isRendering = false
    private var temporaryDirectory: URL?

    /// Desenha e abre o painel de salvar. Um pedido durante outro é ignorado.
    /// - Returns: a mensagem de erro, se não deu certo.
    func begin(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, colorScheme: ColorScheme, name: String
    ) async -> String? {
        guard !isRendering, document == nil else { return nil }
        isRendering = true
        defer { isRendering = false }
        do {
            let url = try await BoardImageExporter.writePNG(
                board: board, model: model, linkPreviewFiles: linkPreviewFiles, colorScheme: colorScheme, name: name)
            temporaryDirectory = url.deletingLastPathComponent()
            document = PNGImageDocument(url: url)
            isExporterPresented = true
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// O painel de salvar fechou (salvou ou cancelou): o PNG temporário não serve mais.
    func finish() {
        isExporterPresented = false
        document = nil
        if let temporaryDirectory { try? FileManager.default.removeItem(at: temporaryDirectory) }
        temporaryDirectory = nil
    }
}

/// O PNG do mural para a folha de compartilhamento, desenhado só quando a pessoa escolhe um destino.
nonisolated struct BoardImageShare: Transferable {
    let makeFile: @MainActor @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            SentTransferredFile(try await item.makeFile(), allowAccessingOriginalFile: false)
        }
    }
}

/// A cópia `.mural` para a folha de compartilhamento, preparada só quando a pessoa escolhe um destino.
nonisolated struct BoardCopyShare: Transferable {
    let makeFile: @MainActor @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .muralPackage) { item in
            SentTransferredFile(try await item.makeFile(), allowAccessingOriginalFile: false)
        }
    }
}
