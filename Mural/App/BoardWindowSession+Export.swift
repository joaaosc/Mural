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
        exportProgress = String(localized: "Preparando imagem…", comment: "Texto de progresso ao exportar a imagem do mural")
        Task { @MainActor [weak self] in
            guard let self else { return }
            let failure = await fileExport.begin(
                board: board, model: model, linkPreviewFiles: files, colorScheme: colorScheme, name: name)
            exportProgress = nil
            // A janela fechou durante o desenho: o PNG pronto não tem para quem ser mostrado.
            if isClosed { fileExport.finish() }
            if let failure {
                notice = SessionNotice(
                    title: String(localized: "Imagem não exportada", comment: "Título do alerta de falha ao exportar a imagem do mural"),
                    message: failure)
            } else if fileExport.lastWasIncomplete {
                showExportWarning(BoardImageExporter.incompleteWarning)
            }
        }
    }

    /// O PNG do mural como está agora, para a folha de compartilhamento. Fica na pasta temporária do contêiner.
    func imageFileForSharing(colorScheme: ColorScheme) async throws -> URL {
        guard let model, canExportImage else { throw BoardImageExportError.renderFailed }
        ink.commitPendingShape()
        exportProgress = String(localized: "Preparando imagem…", comment: "Texto de progresso ao exportar a imagem do mural")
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
        exportProgress = String(
            localized: "Preparando cópia…", comment: "Texto de progresso ao preparar a cópia do mural para compartilhar")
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

    /// As notas que o menu Arquivo e a barra do seletor exportam: a da página aberta ou, no mural, as marcadas que a exportação aceita,
    /// de cima para baixo e, na mesma altura, da esquerda para a direita (o desempate pelo id só deixa a ordem estável).
    var noteExportTargetIDs: [UUID] {
        if case .item(let openID)? = path.last { return canExportNote(openID) ? [openID] : [] }
        return currentSelection.filter(canExportNote).compactMap { model?.item(id: $0) }
            .sorted { ($0.position.y, $0.position.x, $0.id.uuidString) < ($1.position.y, $1.position.x, $1.id.uuidString) }
            .map(\.id)
    }

    /// A única nota que o PDF e "Copiar como Markdown" aceitam: `nil` com nenhuma ou com várias.
    var noteExportTargetID: UUID? {
        let targets = noteExportTargetIDs
        return targets.count == 1 ? targets.first : nil
    }

    /// Exporta as notas como Markdown: uma segue o caminho de `exportNote`; duas ou mais viram uma pasta `<mural> – notas/` com um
    /// `.md` por nota e uma `imagens/` só, e abre o painel de salvar.
    func exportNotes(_ itemIDs: [UUID], music: any MusicProviding = MusicCenter.shared) {
        if itemIDs.count == 1, let itemID = itemIDs.first { return exportNote(itemID, music: music) }
        guard itemIDs.count > 1, itemIDs.allSatisfy(canExportNote), let model else { return }
        exportProgress = String(localized: "Preparando Markdown…", comment: "Texto de progresso ao exportar notas em Markdown")
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            let items = itemIDs.compactMap(noteForExport)
            let name = BoardName.sanitized(
                String(
                    localized: "\(title) – notas",
                    comment: "Nome sugerido da pasta ao exportar várias notas de um mural em Markdown. O valor é o nome do mural"))
            do {
                let folder = try await notesFolder(for: items, name: name, model: model, music: music)
                let failure = SessionNotice(
                    title: String(
                        localized: "Notas não salvas", comment: "Título do alerta quando o painel de salvar notas termina com erro"),
                    message: String(
                        localized: "Não foi possível salvar as notas.",
                        comment: "Mensagem do alerta quando o painel de salvar notas termina com erro"))
                // A janela fechou durante o preparo, ou outro painel abriu: a pasta pronta não tem para quem ser mostrada.
                if isClosed || !fileExport.present(folder, contentType: .folder, name: name, failure: failure) {
                    await TemporaryExports.removeInBackground([folder.deletingLastPathComponent()])
                }
            } catch {
                model.lastError =
                    ErrorMessage.specificMessage(for: error).map {
                        String(
                            localized: "Não foi possível exportar as notas: \($0)",
                            comment: "Erro ao exportar notas: o valor é o motivo, uma frase completa")
                    } ?? String(localized: "Não foi possível exportar as notas.", comment: "Erro ao exportar notas, sem motivo conhecido")
            }
        }
    }

    /// Monta a pasta das notas em `temp/MuralExport-<uuid>`, um `.md` por nota, na ordem de `items`.
    func notesFolder(for items: [BoardItem], name: String, model: BoardModel, music: any MusicProviding) async throws -> URL {
        let imagesFolderName = NoteMarkdownFile.imagesFolderName
        var notes: [(name: String, output: NoteMarkdownOutput)] = []
        for item in items {
            let output = await NoteMarkdownFile.output(
                for: item, model: model, music: music, includingImages: true, imagesFolderName: imagesFolderName)
            notes.append((Self.exportName(for: item), output))
        }
        return try await Self.writeNotes(notes, name: name)
    }

    @concurrent
    private nonisolated static func writeNotes(_ notes: [(name: String, output: NoteMarkdownOutput)], name: String) async throws -> URL {
        try Task.checkCancellation()
        return try NoteMarkdownFile.writeFolder(notes, name: name)
    }

    @concurrent
    private nonisolated static func writeNote(_ output: NoteMarkdownOutput, name: String) async throws -> URL {
        try Task.checkCancellation()
        return try NoteMarkdownFile.write(output, name: name)
    }

    /// Exporta a nota para um arquivo e abre o painel de salvar: `Nome.md` (ou a pasta `Nome/`, se a nota tem imagens) ou `Nome.pdf`.
    func exportNote(_ itemID: UUID, format: NoteExportFormat = .markdown, music: any MusicProviding = MusicCenter.shared) {
        guard canExportNote(itemID), let model else { return }
        exportProgress =
            format == .pdf
            ? String(localized: "Preparando PDF…", comment: "Texto de progresso ao exportar uma nota em PDF")
            : String(localized: "Preparando Markdown…", comment: "Texto de progresso ao exportar notas em Markdown")
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { exportProgress = nil }
            guard let item = noteForExport(itemID) else { return }
            let name = Self.exportName(for: item)
            do {
                let (url, type) = try await noteFile(for: item, name: name, format: format, model: model, music: music)
                let failure = SessionNotice(
                    title: String(
                        localized: "Nota não salva", comment: "Título do alerta quando o painel de salvar uma nota termina com erro"),
                    message: String(
                        localized: "Não foi possível salvar a nota.",
                        comment: "Mensagem do alerta quando o painel de salvar uma nota termina com erro"))
                // A janela fechou durante o preparo, ou outro painel abriu: o arquivo pronto não tem para quem ser mostrado.
                if isClosed || !fileExport.present(url, contentType: type, name: name, failure: failure) {
                    await TemporaryExports.removeInBackground([url.deletingLastPathComponent()])
                }
            } catch {
                model.lastError =
                    ErrorMessage.specificMessage(for: error).map {
                        String(
                            localized: "Não foi possível exportar a nota: \($0)",
                            comment: "Erro ao exportar uma nota: o valor é o motivo, uma frase completa")
                    } ?? String(localized: "Não foi possível exportar a nota.", comment: "Erro ao exportar uma nota, sem motivo conhecido")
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
            let url = try await Self.writeNote(output, name: name)
            return (url, output.images.isEmpty ? .markdown : .folder)
        case .pdf:
            let completed = await NoteMarkdownCards.completedMusic(in: item, using: music)
            let container = FileManager.default.temporaryDirectory
                .appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
            let url = container.appendingPathComponent("\(name).pdf", isDirectory: false)
            do {
                try await NotePDFRenderer.write(item, model: model, completedMusic: completed, to: url)
            } catch {
                await TemporaryExports.removeInBackground([container])
                throw error
            }
            return (url, .pdf)
        }
    }

    /// Copia a nota como texto Markdown (imagens só como texto alternativo).
    func copyNoteAsMarkdown(_ itemID: UUID, music: any MusicProviding = MusicCenter.shared) {
        guard canExportNote(itemID), let model else { return }
        exportProgress = String(localized: "Preparando Markdown…", comment: "Texto de progresso ao exportar notas em Markdown")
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
        item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(
                localized: "Nota", comment: "Nome sugerido para o arquivo de uma nota sem título ao exportá-la; «nota» é um tipo de cartão")
            : BoardName.sanitized(item.title)
    }

    /// Mostra um aviso leve que some depois de alguns segundos.
    func showExportWarning(_ message: String) {
        exportWarning = message
        Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            if self?.exportWarning == message { self?.exportWarning = nil }
        }
    }
}

enum BoardCopyShareError: PortugueseLocalizedError {
    case notReady
    case busy
    case changedDuringExport

    var errorDescription: String? {
        switch self {
        case .notReady:
            String(localized: "Não foi possível preparar o mural para compartilhar.", comment: "Erro ao compartilhar uma cópia do mural")
        case .busy: String(localized: "Outra exportação deste mural está em andamento.", comment: "Erro ao compartilhar uma cópia do mural")
        case .changedDuringExport:
            String(
                localized: "O mural mudou durante o preparo da cópia. Tente enviar de novo.",
                comment: "Erro ao compartilhar uma cópia do mural")
        }
    }
}
