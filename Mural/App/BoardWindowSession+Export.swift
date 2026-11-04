import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// Dá para exportar ou compartilhar agora: o mural carregou e nenhuma exportação, envio ou cópia está em andamento.
    var canExportImage: Bool {
        model != nil && !isClosed && !imageExport.isRendering && imageExport.document == nil
            && exportProgress == nil && !isPreparingExport && exportTransfer == nil && exportDocument == nil
            && !isExporterPresented && !isFinishingExport
    }

    /// Desenha o mural inteiro e abre o painel de salvar o PNG.
    func exportImage(colorScheme: ColorScheme) {
        guard canExportImage, let model else { return }
        // A forma nas alças sai na imagem: é concluída antes de o mural ser lido.
        ink.commitPendingShape()
        let name = BoardName.sanitized(title)
        let files = LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: boardID))
        let board = model.board
        exportProgress = "Preparando imagem…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            let failure = await imageExport.begin(
                board: board, model: model, linkPreviewFiles: files, colorScheme: colorScheme, name: name)
            exportProgress = nil
            // A janela fechou durante o desenho: o PNG pronto não tem para quem ser mostrado.
            if isClosed { imageExport.finish() }
            if let failure {
                notice = SessionNotice(title: "Imagem não exportada", message: failure)
            } else if imageExport.lastWasIncomplete {
                showExportWarning(BoardImageExporter.incompleteWarning)
            }
        }
    }

    /// O PNG do mural como está agora, para a folha de compartilhamento. Fica na pasta temporária do contêiner.
    func imageFileForSharing(colorScheme: ColorScheme) async throws -> URL {
        guard let model, canExportImage else { throw BoardImageExportError.renderFailed }
        ink.commitPendingShape()
        exportProgress = "Preparando imagem…"
        defer { exportProgress = nil }
        let file = try await BoardImageExporter.writePNG(
            board: model.board, model: model,
            linkPreviewFiles: LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: boardID)),
            colorScheme: colorScheme, name: BoardName.sanitized(title))
        if file.isThumbnailsIncomplete { showExportWarning(BoardImageExporter.incompleteWarning) }
        return file.url
    }

    /// A cópia `.mural` (a mesma de "Salvar uma Cópia…", sem a localização das fotos) para a folha de compartilhamento.
    ///
    /// Tem as mesmas proteções de "Salvar uma Cópia…": não roda junto de outra exportação, confere se o mural mudou durante o
    /// preparo (nesse caso a cópia é descartada e o envio falha, para a pessoa tentar de novo) e apaga o que sobrou em qualquer falha.
    /// O pacote sai da pasta de transferências da biblioteca para uma pasta temporária com o nome do mural, que é o nome que
    /// quem recebe vê. Fica lá até o sistema limpar a pasta temporária; `TemporaryExports.sweep` apaga as esquecidas no lançamento.
    func copyFileForSharing() async throws -> URL {
        guard canBeginSaveCopy else { throw BoardCopyShareError.busy }
        exportProgress = "Preparando cópia…"
        defer { exportProgress = nil }
        let capturedRoute = route
        let capturedBoardID = boardID
        guard await flushAndPrepareToLeaveSuccessfully(), !isDirty, route == capturedRoute, boardID == capturedBoardID else {
            throw BoardCopyShareError.notReady
        }
        let capturedGeneration = generation
        let packageURL = try await registry.library.exportPackage(
            capturedRoute, profile: .share(includeLocation: false),
            previewsDirectory: LaunchConfiguration.linkPreviewsDirectory(for: capturedBoardID))
        guard boardID == capturedBoardID, generation == capturedGeneration else {
            try? await registry.library.cleanupTransfer(packageURL)
            throw BoardCopyShareError.changedDuringExport
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralShare-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let named = directory.appendingPathComponent("\(BoardName.sanitized(title)).mural", isDirectory: true)
            try FileManager.default.moveItem(at: packageURL, to: named)
            return named
        } catch {
            try? FileManager.default.removeItem(at: directory)
            try? await registry.library.cleanupTransfer(packageURL)
            throw error
        }
    }

    /// Mostra um aviso leve que some depois de alguns segundos.
    func showExportWarning(_ message: String) {
        exportWarning = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.exportWarning == message { self?.exportWarning = nil }
        }
    }
}

enum BoardCopyShareError: LocalizedError {
    case notReady
    case busy
    case changedDuringExport

    var errorDescription: String? {
        switch self {
        case .notReady: "Não foi possível preparar o mural para compartilhar."
        case .busy: "Outra exportação deste mural está em andamento."
        case .changedDuringExport: "O mural mudou durante o preparo da cópia. Tente enviar de novo."
        }
    }
}
