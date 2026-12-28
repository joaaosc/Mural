import AppKit
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// O que sai de um cartão de tabela sem o pacote de gráficos: os dados em CSV ou o desenho em PNG.
enum TableExportFormat {
    case csv, chartImage
}

extension BoardWindowSession {
    /// Grava o arquivo na pasta temporária do contêiner e abre o painel de salvar.
    func exportTable(_ itemID: UUID, as format: TableExportFormat) {
        guard let item = model?.item(id: itemID), let table = item.table else { return }
        exportFile(of: item, as: format == .csv ? .commaSeparatedText : .png, failure: Self.tableFailure) { name in
            switch format {
            case .csv: try await Self.writeCSV(table, name: name)
            case .chartImage: try await Self.writeChart(of: table, title: item.title, name: name)
            }
        }
    }

    func requestFigureExport(_ itemID: UUID) {
        guard NumberKitAccess.isUnlocked else { return }
        // A folha mostra o que está na tela, mesmo com o cursor ainda num campo.
        commitPageDrafts()
        guard canExportImage, let item = model?.item(id: itemID), FigureRenderer.canRender(item) else { return }
        figureExport = item
    }

    /// Grava a figura do gráfico ou da função e abre o painel de salvar. Recebe o cartão, e não o id: sai o que a prévia mostrou, mesmo
    /// que ele mude ou suma por baixo da folha.
    func exportFigure(of item: BoardItem, options: FigureOptions) {
        exportFile(of: item, as: options.format.contentType, failure: Self.figureFailure) { name in
            switch options.format {
            case .pdf:
                guard let data = FigureRenderer.pdf(of: item, options: options) else { throw BoardImageExportError.renderFailed }
                return try await Self.write(data, name: "\(name).pdf")
            case .png:
                guard let image = FigureRenderer.image(of: item, options: options) else { throw BoardImageExportError.renderFailed }
                return try await BoardImageExporter.encodePNG(image, name: name, pixelsPerInch: 72 * options.size.pixelScale)
            }
        }
    }

    /// Os dois tipos juntos: Word, Pages e Keynote colam o PDF nítido, e quem só aceita imagem usa a outra.
    func copyFigure(of item: BoardItem, options: FigureOptions, to pasteboard: NSPasteboard = .general) async {
        guard let pdf = FigureRenderer.pdf(of: item, options: options), let image = FigureRenderer.image(of: item, options: options),
            let png = await Self.png(image, size: options.size.points)
        else {
            notice = Self.figureFailure
            return
        }
        let content = NSPasteboardItem()
        content.setData(pdf, forType: .pdf)
        content.setData(png, forType: .png)
        pasteboard.clearContents()
        pasteboard.writeObjects([content])
    }

    /// Comprimir milhões de pontos leva tempo: fora do ator principal, a janela não trava.
    @concurrent
    nonisolated private static func png(_ image: CGImage, size: CGSize) async -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = size
        return bitmap.representation(using: .png, properties: [:])
    }

    private static var figureFailure: SessionNotice {
        SessionNotice(
            title: String(localized: "Figura não exportada", comment: "Título do alerta de falha ao exportar ou copiar um gráfico"),
            message: String(
                localized: "Não foi possível criar a figura deste gráfico.",
                comment: "Mensagem do alerta de falha ao exportar ou copiar um gráfico"))
    }

    private static var tableFailure: SessionNotice {
        SessionNotice(
            title: String(localized: "Tabela não exportada", comment: "Título do alerta de falha ao exportar um cartão de tabela"),
            message: String(
                localized: "Não foi possível salvar o arquivo da tabela.",
                comment: "Mensagem do alerta de falha ao exportar um cartão de tabela"))
    }

    private func exportFile(
        of item: BoardItem, as contentType: UTType, failure: SessionNotice, write: @escaping (String) async throws -> URL
    ) {
        guard canExportImage else { return }
        let capturedEpoch = presentationEpoch
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = title.isEmpty ? item.kind.creationTitle : BoardName.sanitized(title)
        exportProgress = String(localized: "Preparando arquivo…", comment: "Texto de progresso ao exportar um cartão de tabela")
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            do {
                let url = try await write(name)
                if isClosed || isPresentationSuspended || presentationEpoch != capturedEpoch
                    || !fileExport.present(url, contentType: contentType, failure: failure)
                {
                    await TemporaryExports.removeInBackground([url.deletingLastPathComponent()])
                }
            } catch {
                notice = failure
            }
        }
    }

    static func writeCSV(_ table: TableSnapshot, name: String) async throws -> URL {
        // Com a marca de UTF-8 no começo, o Excel lê os acentos certos ao abrir o arquivo com dois cliques.
        try await write(encodedCSV(table), name: "\(name).csv")
    }

    @concurrent
    nonisolated private static func encodedCSV(_ table: TableSnapshot) async -> Data { Data([0xEF, 0xBB, 0xBF] + Array(table.csv().utf8)) }

    @concurrent
    nonisolated private static func write(_ data: Data, name: String) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name, isDirectory: false)
        do {
            try data.write(to: url)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        return url
    }

    static func writeChart(of table: TableSnapshot, title: String, name: String) async throws -> URL {
        guard let image = chartImage(of: table, title: title) else { throw BoardImageExportError.renderFailed }
        return try await BoardImageExporter.encodePNG(image, name: name)
    }

    /// Copia só o desenho do gráfico; "Copiar" no cartão leva os dados.
    func copyChartImage(_ itemID: UUID, to pasteboard: NSPasteboard = .general) {
        guard let item = model?.item(id: itemID), let table = item.table, let image = Self.chartImage(of: table, title: item.title) else {
            return
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([NSImage(cgImage: image, size: Self.chartImageSize)])
    }

    private static let chartImageSize = CGSize(width: 720, height: 450)

    /// O gráfico sobre branco, na aparência clara, em resolução dobrada: serve para um documento ou uma apresentação.
    static func chartImage(of table: TableSnapshot, title: String) -> CGImage? {
        guard let chart = table.chart else { return nil }
        let title = chart.title ?? title
        let content = VStack(alignment: .leading, spacing: 12) {
            if !title.isEmpty { Text(title).font(.title2.weight(.semibold)) }
            TableChart(table: table, chart: chart, font: .body)
        }
        .padding(24)
        .frame(width: chartImageSize.width, height: chartImageSize.height)
        .background(.white)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.isOpaque = true
        return renderer.cgImage
    }
}
