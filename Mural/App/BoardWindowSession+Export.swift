import AppKit
import Foundation
import MuralKit
import SwiftUI
import UniformTypeIdentifiers

extension BoardWindowSession {
    /// Dá para exportar ou compartilhar agora: o mural carregou e nenhuma exportação, envio ou cópia está em andamento.
    var canExportImage: Bool {
        model != nil && !isClosed && !fileExport.isRendering && fileExport.document == nil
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
            let failure = await fileExport.begin(
                board: board, model: model, linkPreviewFiles: files, colorScheme: colorScheme, name: name)
            exportProgress = nil
            // A janela fechou durante o desenho: o PNG pronto não tem para quem ser mostrado.
            if isClosed { fileExport.finish() }
            if let failure {
                notice = SessionNotice(title: "Imagem não exportada", message: failure)
            } else if fileExport.lastWasIncomplete {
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

    // MARK: Exportar nota

    /// Cartão de texto, não vazio, que a exportação de nota aceita, sem outra exportação em curso.
    func canExportNote(_ itemID: UUID) -> Bool {
        // Nota nova em edição: vale o que está digitado no rascunho, não o item ainda vazio no mural.
        guard canExportImage, let item = itemWithDraft(itemID), !item.isBlank else { return false }
        return item.kind == .text || item.kind == .sticky || item.kind == .checklist
    }

    /// A nota aberta na página ou, no mural, exatamente um cartão de texto marcado: o alvo do menu Arquivo.
    var noteExportTargetID: UUID? {
        let id: UUID?
        if case .item(let openID)? = path.last {
            id = openID
        } else {
            let marked = currentSelection
            id = marked.count == 1 ? marked.first : nil
        }
        guard let id, canExportNote(id) else { return nil }
        return id
    }

    /// Exporta a nota para um arquivo e abre o painel de salvar: `Nome.md` (ou a pasta `Nome/`, se a nota tem imagens) ou `Nome.pdf`.
    func exportNote(_ itemID: UUID, format: NoteExportFormat = .markdown, music: any MusicProviding = MusicCenter.shared) {
        guard canExportNote(itemID), let model else { return }
        exportProgress = format == .pdf ? "Preparando PDF…" : "Preparando Markdown…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            guard let item = noteForExport(itemID) else { return }
            let name = Self.exportName(for: item)
            do {
                let (url, type) = try await noteFile(for: item, name: name, format: format, model: model, music: music)
                let failure = SessionNotice(title: "Nota não salva", message: "Não foi possível salvar a nota.")
                // A janela fechou durante o preparo, ou outro painel abriu: o arquivo pronto não tem para quem ser mostrado.
                if isClosed || !fileExport.present(url, contentType: type, name: name, failure: failure) {
                    try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                }
            } catch {
                model.lastError = "Não foi possível exportar a nota: \(error.localizedDescription)"
            }
        }
    }

    /// Monta o arquivo (ou a pasta) da nota em `temp/MuralExport-<uuid>` e diz o tipo dele para o painel de salvar.
    func noteFile(
        for item: BoardItem, name: String, format: NoteExportFormat, model: BoardModel, music: any MusicProviding
    ) async throws -> (URL, UTType) {
        switch format {
        case .markdown:
            let output = await NoteMarkdownFile.output(for: item, model: model, music: music, includingImages: true)
            let url = try await Task.detached(priority: .userInitiated) {
                try NoteMarkdownFile.write(output, name: name)
            }.value
            return (url, output.images.isEmpty ? .markdown : .folder)
        case .pdf:
            let completed = await NoteMarkdownCards.completedMusic(in: item, using: music)
            let container = FileManager.default.temporaryDirectory
                .appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
            let url = container.appendingPathComponent("\(name).pdf", isDirectory: false)
            do {
                try NotePDFRenderer.write(item, model: model, completedMusic: completed, to: url)
            } catch {
                try? FileManager.default.removeItem(at: container)
                throw error
            }
            return (url, .pdf)
        }
    }

    /// Copia a nota como texto Markdown (imagens só como texto alternativo).
    func copyNoteAsMarkdown(_ itemID: UUID, music: any MusicProviding = MusicCenter.shared) {
        guard canExportNote(itemID), let model else { return }
        exportProgress = "Preparando Markdown…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            guard let item = noteForExport(itemID) else { return }
            let output = await NoteMarkdownFile.output(for: item, model: model, music: music, includingImages: false)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(output.text, forType: .string)
        }
    }

    /// A nota como está agora: o rascunho em edição é publicado antes e, se o mural o recusou (somente leitura), vale por cima,
    /// porque é o que a pessoa vê.
    func noteForExport(_ itemID: UUID) -> BoardItem? {
        commitNoteDrafts()
        return itemWithDraft(itemID)
    }

    /// O cartão do mural com o rascunho em edição por cima, se houver.
    private func itemWithDraft(_ itemID: UUID) -> BoardItem? {
        guard var item = model?.item(id: itemID) else { return nil }
        if let draft = noteDrafts[itemID] {
            item.title = draft.title
            item.text = draft.text
        }
        return item
    }

    /// O nome do arquivo: o título da nota; sem título, "Nota".
    static func exportName(for item: BoardItem) -> String {
        item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nota" : BoardName.sanitized(item.title)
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
