import AppKit
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

/// O que sai de um cartão de tabela: os dados em CSV ou o desenho do gráfico em PNG.
enum TableExportFormat {
    case csv, chartImage
}

extension BoardWindowSession {
    /// Grava o arquivo na pasta temporária do contêiner e abre o painel de salvar.
    func exportTable(_ itemID: UUID, as format: TableExportFormat) {
        guard canExportImage, let item = model?.item(id: itemID), let table = item.table else { return }
        let capturedEpoch = presentationEpoch
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = title.isEmpty ? ItemKind.table.creationTitle : BoardName.sanitized(title)
        exportProgress = String(localized: "Preparando arquivo…", comment: "Texto de progresso ao exportar um cartão de tabela")
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            let failure = SessionNotice(
                title: String(localized: "Tabela não exportada", comment: "Título do alerta de falha ao exportar um cartão de tabela"),
                message: String(
                    localized: "Não foi possível salvar o arquivo da tabela.",
                    comment: "Mensagem do alerta de falha ao exportar um cartão de tabela"))
            do {
                let url =
                    switch format {
                    case .csv: try await Self.writeCSV(table, name: name)
                    case .chartImage: try await Self.writeChart(of: table, title: item.title, name: name)
                    }
                if isClosed || isPresentationSuspended || presentationEpoch != capturedEpoch
                    || !fileExport.present(url, contentType: format == .csv ? .commaSeparatedText : .png, name: name, failure: failure)
                {
                    await TemporaryExports.removeInBackground([url.deletingLastPathComponent()])
                }
            } catch {
                notice = failure
            }
        }
    }

    @concurrent
    nonisolated static func writeCSV(_ table: TableSnapshot, name: String) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).csv", isDirectory: false)
        do {
            // Com a marca de UTF-8 no começo, o Excel lê os acentos certos ao abrir o arquivo com dois cliques.
            try Data([0xEF, 0xBB, 0xBF] + Array(table.csv().utf8)).write(to: url)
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
