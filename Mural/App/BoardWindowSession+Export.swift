import Foundation
import MuralKit
import SwiftUI

extension BoardWindowSession {
    /// Dá para exportar ou compartilhar agora: o mural carregou e nenhuma exportação está em andamento.
    var canExportImage: Bool {
        model != nil && !isClosed && !imageExport.isRendering && imageExport.document == nil
    }

    /// Desenha o mural inteiro e abre o painel de salvar o PNG.
    func exportImage(colorScheme: ColorScheme) {
        guard canExportImage, let model else { return }
        let name = BoardName.sanitized(title)
        let files = LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: boardID))
        let board = model.board
        Task { @MainActor [weak self] in
            guard let self else { return }
            let failure = await imageExport.begin(
                board: board, model: model, linkPreviewFiles: files, colorScheme: colorScheme, name: name)
            if let failure { notice = SessionNotice(title: "Imagem não exportada", message: failure) }
        }
    }

    /// O PNG do mural como está agora, para a folha de compartilhamento. Fica na pasta temporária do contêiner.
    func imageFileForSharing(colorScheme: ColorScheme) async throws -> URL {
        guard let model else { throw BoardImageExportError.renderFailed }
        return try await BoardImageExporter.writePNG(
            board: model.board, model: model,
            linkPreviewFiles: LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: boardID)),
            colorScheme: colorScheme, name: BoardName.sanitized(title))
    }

    /// A cópia `.mural` (a mesma de "Salvar uma Cópia…", sem a localização das fotos) para a folha de compartilhamento.
    ///
    /// O pacote sai da pasta de transferências da biblioteca para uma pasta temporária com o nome do mural, que é o nome que
    /// quem recebe vê. Fica lá até o sistema limpar a pasta temporária do contêiner.
    func copyFileForSharing() async throws -> URL {
        let capturedRoute = route
        let capturedBoardID = boardID
        guard await flushAndPrepareToLeaveSuccessfully(), !isDirty, route == capturedRoute else {
            throw BoardCopyShareError.notReady
        }
        let packageURL = try await registry.library.exportPackage(
            capturedRoute, profile: .share(includeLocation: false),
            previewsDirectory: LaunchConfiguration.linkPreviewsDirectory(for: capturedBoardID))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralShare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let named = directory.appendingPathComponent("\(BoardName.sanitized(title)).mural", isDirectory: true)
        try FileManager.default.moveItem(at: packageURL, to: named)
        return named
    }
}

enum BoardCopyShareError: LocalizedError {
    case notReady

    var errorDescription: String? { "Não foi possível preparar o mural para compartilhar." }
}
