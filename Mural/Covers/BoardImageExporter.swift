import CoreGraphics
import ImageIO
import MuralDiagram
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// O mural inteiro em tamanho real: a caixa que envolve os cartões soltos, os textos livres e a tinta, mais uma margem.
///
/// Parecido com `BoardCoverView`, mas sem reduzir nada: cada cartão é o `CardView` do mural, na posição que tem nele.
/// O tema e a aparência (clara ou escura) são os de quem pediu a imagem. Fica de fora o que o `ImageRenderer` não desenha
/// (vidro e material), como na capa. Imagens dentro de notas também ficam de fora e saem como quadro cinza, herança da capa.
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
            // Como no mural, os diagramas ficam entre os cartões e os textos livres (a mesma view de desenho, sem gestos).
            ForEach(layout.diagrams) { diagram in
                let origin = origin(of: diagram.position)
                DiagramPreview(diagram: diagram.diagram)
                    .frame(width: diagram.drawnSize.width, height: diagram.drawnSize.height, alignment: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
            // Como no mural, os textos livres ficam por cima dos cartões.
            ForEach(layout.freeTexts.indices, id: \.self) { index in
                let freeText = layout.freeTexts[index]
                let origin = origin(of: freeText.position)
                ExportFreeText(text: freeText.text, size: layout.freeTextSizes[index])
                    .offset(x: origin.x, y: origin.y)
            }
            // A tinta por cima de tudo, como no mural, em tamanho real.
            if !layout.strokes.isEmpty {
                InkPictureLayer(strokes: layout.strokes, scale: 1, origin: origin(of: .zero))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        // A imagem exportada nunca busca nada na rede: o cartão de lugar desenha o mapa do cache ou o pino.
        .environment(\.remoteContentAllowed, false)
        // A capa do Apple Music só aparece dentro do app (decisão de 27/11): na imagem fica o título sobre a cor dela.
        .environment(\.showsMusicArtwork, false)
    }

    /// Onde um ponto do mural cai na imagem: o canto do conteúdo vai para a margem.
    private func origin(of point: BoardPoint) -> CGPoint {
        CGPoint(x: point.x - layout.contentOrigin.x + margin, y: point.y - layout.contentOrigin.y + margin)
    }
}

/// Texto livre na imagem exportada. Como `CoverFreeText`, mas o papel e o texto seguem a aparência de quem pediu a imagem:
/// o branco translúcido da capa (sempre clara) deixaria o texto branco da aparência escura ilegível.
struct ExportFreeText: View {
    let text: String
    let size: BoardSize

    @Environment(\.colorScheme) private var colorScheme

    /// Papel do texto: claro e translúcido na aparência clara, escuro na escura.
    static func paper(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.black.opacity(0.45) : Color.white.opacity(0.55)
    }

    /// Cor das letras: escura sobre o papel claro, branca sobre o escuro.
    static func ink(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? .white : .black
    }

    var body: some View {
        Text(text.isEmpty ? CoverFreeText.placeholder : text)
            .font(.system(size: BoardFreeTextView.fontSize(for: size)))
            .foregroundStyle(Self.ink(for: colorScheme))
            .multilineTextAlignment(.center)
            .lineLimit(10)
            .minimumScaleFactor(0.65)
            .frame(width: size.width, height: size.height)
            .clipped()
            .background(Self.paper(for: colorScheme), in: .rect(cornerRadius: 24))
    }
}

/// O que `render` devolve: a imagem e se alguma miniatura ficou de fora.
struct BoardImageRendering {
    let image: CGImage
    /// Há mais miniaturas do que o cache comporta, ou alguma não carregou: parte das fotos pode sair em cinza.
    let isThumbnailsIncomplete: Bool
}

/// O PNG gravado e se ele saiu com miniaturas faltando.
struct BoardImageFile {
    let url: URL
    let isThumbnailsIncomplete: Bool
}

/// Desenha o mural inteiro numa imagem PNG.
///
/// Limite de mídia: o `ImageRenderer` desenha uma vez só, lendo as miniaturas aquecidas (`BoardCoverRenderer.warm`, cerca de
/// 1,6 MB por miniatura de 640 px). Com mais pedidos do que `maximumThumbnails`, o cache descarta as mais antigas antes do
/// desenho e cartões saem com o quadro cinza. Aquecer e desenhar em lotes não resolve, porque o desenho é um só; por isso o
/// mural grande é exportado mesmo assim e a pessoa é avisada.
enum BoardImageExporter {
    /// Quantas miniaturas o desenho segura (cerca de 240 MB, 1,6 MB cada).
    static let maximumThumbnails = 150
    /// Há miniaturas demais para o cache garantir todas.
    static func exceedsThumbnailBudget(requestCount: Int) -> Bool { requestCount > maximumThumbnails }
    /// Frase do aviso leve quando a imagem pode ter miniaturas em cinza.
    static var incompleteWarning: String {
        String(
            localized: "Mural grande: algumas miniaturas podem sair em cinza.",
            comment: "Aviso leve ao exportar a imagem de um mural muito grande: algumas fotos podem aparecer como retângulos cinza")
    }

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
        for diagram in layout.diagrams {
            maxX = max(maxX, diagram.position.x + diagram.drawnSize.width)
            maxY = max(maxY, diagram.position.y + diagram.drawnSize.height)
        }
        if let ink = layout.inkBounds {
            maxX = max(maxX, ink.maxX)
            maxY = max(maxY, ink.maxY)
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
        await renderReporting(board: board, model: model, linkPreviewFiles: linkPreviewFiles, colorScheme: colorScheme)?.image
    }

    /// Como `render`, dizendo também se alguma miniatura ficou de fora.
    static func renderReporting(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, colorScheme: ColorScheme
    ) async -> BoardImageRendering? {
        let layout = BoardCoverLayout.make(
            for: board, coverWidth: 1, coverHeight: 1, maximumItems: Int.max)
        let (size, scale) = geometry(for: layout)
        let requests = BoardCoverRenderer.thumbnailRequests(
            for: layout, model: model, linkPreviewFiles: linkPreviewFiles, includingMusicArtwork: false)
        let warmed = await BoardCoverRenderer.warm(requests)
        // Sem nada suspenso daqui até o `cgImage`: as miniaturas aquecidas valem pelo `withPinned`. O que faltar sairá cinza.
        let missing = requests.contains { warmed[$0] == nil }
        let renderer = ImageRenderer(
            content: BoardExportView(layout: layout, model: model, size: size, margin: margin)
                .environment(\.colorScheme, colorScheme)
                .environment(\.linkPreviewFiles, linkPreviewFiles))
        renderer.scale = scale
        renderer.isOpaque = true
        guard let image = ThumbnailCache.shared.withPinned(warmed, { renderer.cgImage }) else { return nil }
        return BoardImageRendering(
            image: image, isThumbnailsIncomplete: missing || exceedsThumbnailBudget(requestCount: requests.count))
    }

    /// Desenha o mural e grava o PNG numa pasta nova da pasta temporária do contêiner, com o nome pedido.
    /// O desenho fica no ator principal (o `ImageRenderer` exige); a codificação do PNG e a escrita vão para fora dele.
    /// - Returns: o endereço do PNG; a pasta que o contém é de quem o recebe apagar.
    static func writePNG(
        board: Board, model: BoardModel, linkPreviewFiles: LinkPreviewFiles?, colorScheme: ColorScheme, name: String
    ) async throws -> BoardImageFile {
        guard
            let rendering = await renderReporting(
                board: board, model: model, linkPreviewFiles: linkPreviewFiles, colorScheme: colorScheme)
        else { throw BoardImageExportError.renderFailed }
        let image = rendering.image
        let url = try await Task.detached(priority: .userInitiated) {
            try encodePNG(image, name: name)
        }.value
        return BoardImageFile(url: url, isThumbnailsIncomplete: rendering.isThumbnailsIncomplete)
    }

    /// Codifica e grava, fora do ator principal. Qualquer falha apaga a pasta criada.
    nonisolated private static func encodePNG(_ image: CGImage, name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png", isDirectory: false)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            try? FileManager.default.removeItem(at: directory)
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

enum BoardImageExportError: PortugueseLocalizedError {
    case renderFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed:
            String(
                localized: "Não foi possível desenhar a imagem do mural.",
                comment: "Erro ao exportar a imagem de um mural: falha ao desenhar")
        case .writeFailed:
            String(
                localized: "Não foi possível gravar a imagem do mural.",
                comment: "Erro ao exportar a imagem de um mural: falha ao gravar o arquivo")
        }
    }
}

/// O arquivo (ou a pasta) já gravado na pasta temporária, entregue ao painel de salvar do `fileExporter`: o PNG do mural, o
/// Markdown de uma nota ou a pasta com o Markdown e as imagens dela.
final class ExportFileDocument: WritableDocument {
    struct Snapshot: Sendable {
        let url: URL
    }

    static let writableContentTypes: [UTType] = [.png, .markdown, .folder, .pdf]

    private let url: URL
    /// O nome proposto pelo painel de salvar, sem a extensão.
    let suggestedName: String

    init(url: URL, suggestedName: String) {
        self.url = url
        self.suggestedName = suggestedName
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

/// Estado do painel de salvar de uma exportação em arquivo de uma janela ("Exportar como Imagem…", "Exportar Nota"): mostra o painel
/// para o arquivo pronto e apaga a pasta temporária dele no fim.
@MainActor
@Observable
final class FileExportController {
    private(set) var document: ExportFileDocument?
    /// O tipo do arquivo mostrado no painel.
    private(set) var contentType: UTType = .png
    /// O aviso de falha do tipo de exportação em curso, mostrado se o painel terminar com erro.
    private(set) var failureNotice = SessionNotice(
        title: String(
            localized: "Arquivo não salvo", comment: "Título do alerta quando o painel de salvar um arquivo exportado termina com erro"),
        message: String(
            localized: "Não foi possível salvar o arquivo.",
            comment: "Mensagem do alerta quando o painel de salvar um arquivo exportado termina com erro"))
    var isExporterPresented = false
    private(set) var isRendering = false
    /// A última imagem pronta pode ter miniaturas em cinza (mural grande).
    private(set) var lastWasIncomplete = false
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
            let file = try await BoardImageExporter.writePNG(
                board: board, model: model, linkPreviewFiles: linkPreviewFiles, colorScheme: colorScheme, name: name)
            lastWasIncomplete = file.isThumbnailsIncomplete
            // O desenho acabou: sem baixar a marca aqui, o `present` (que recusa pedidos durante um desenho) recusaria este mesmo.
            isRendering = false
            present(
                file.url, contentType: .png, name: name,
                failure: SessionNotice(
                    title: String(
                        localized: "Imagem não salva",
                        comment: "Título do alerta quando o painel de salvar a imagem de um mural termina com erro"),
                    message: String(
                        localized: "Não foi possível salvar a imagem do mural.",
                        comment: "Mensagem do alerta quando o painel de salvar a imagem de um mural termina com erro")))
            return nil
        } catch {
            return ErrorMessage.message(for: error)
        }
    }

    /// Abre o painel de salvar para um arquivo ou pasta já montado em `MuralExport-<uuid>`. Um pedido durante outro é ignorado.
    /// - Returns: `false` se havia outro painel em curso (a pasta temporária fica com quem chamou).
    @discardableResult
    func present(_ url: URL, contentType: UTType, name: String, failure: SessionNotice) -> Bool {
        guard !isRendering, document == nil else { return false }
        temporaryDirectory = url.deletingLastPathComponent()
        self.contentType = contentType
        failureNotice = failure
        document = ExportFileDocument(url: url, suggestedName: name)
        isExporterPresented = true
        return true
    }

    /// O painel de salvar fechou (salvou ou cancelou): o arquivo temporário não serve mais.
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
