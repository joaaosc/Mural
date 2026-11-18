import Foundation
import MuralKit

/// O texto Markdown de uma nota e as imagens dela que vão junto (arquivos de `Items/`). Só `String` e `URL` cruzam para fora do
/// ator principal.
struct NoteMarkdownOutput: Sendable, Equatable {
    let text: String
    let images: [URL]
}

/// Os formatos de exportação de uma nota. O PDF entra aqui como mais um caso.
enum NoteExportFormat: Sendable {
    case markdown
}

enum NoteMarkdownFile {
    /// O texto Markdown de `item`, com as músicas pobres completadas pelo catálogo. Com `includingImages`, as imagens da nota viram
    /// `imagens/<nome>` e entram em `images`; sem ele, só o texto alternativo (para copiar como texto).
    @MainActor
    static func output(
        for item: BoardItem, model: BoardModel, music: any MusicProviding, includingImages: Bool
    ) async -> NoteMarkdownOutput {
        let completed = await NoteMarkdownCards.completedMusic(in: item, using: music)
        var embedded: Set<MusicSnapshot> = []
        for attachment in item.embeddedCards {
            if case .music(let snapshot)? = attachment.card { embedded.insert(snapshot) }
        }
        var images: [URL] = []
        let text = NoteMarkdownExport.markdown(
            for: item,
            cardLine: { card, title in
                guard case .music(let snapshot) = card else { return NoteMarkdownCards.line(for: card, title: title) }
                if let full = completed[snapshot] { return NoteMarkdownCards.line(for: .music(full), title: title) }
                // Endereço sozinho no parágrafo que o catálogo não respondeu: o parágrafo fica como está.
                return embedded.contains(snapshot) ? NoteMarkdownCards.line(for: card, title: title) : nil
            },
            imagePath: { name in
                guard includingImages, let url = model.noteImageURL(named: name),
                    FileManager.default.fileExists(atPath: url.path)
                else { return nil }
                if !images.contains(url) { images.append(url) }
                return "imagens/\(name)"
            })
        return NoteMarkdownOutput(text: text, images: images)
    }

    /// Grava o resultado numa pasta nova da pasta temporária: `Nome.md`, ou, com imagens, a pasta `Nome/` com `Nome.md` e
    /// `imagens/`. Qualquer falha apaga o que foi criado.
    /// - Returns: o arquivo ou a pasta; quem recebe apaga a pasta que o contém (`MuralExport-<uuid>`).
    nonisolated static func write(_ output: NoteMarkdownOutput, name: String) throws -> URL {
        let fileManager = FileManager.default
        let container = fileManager.temporaryDirectory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: container, withIntermediateDirectories: true)
            if output.images.isEmpty {
                let file = container.appendingPathComponent("\(name).md", isDirectory: false)
                try Data(output.text.utf8).write(to: file, options: .atomic)
                return file
            }
            let folder = container.appendingPathComponent(name, isDirectory: true)
            let imagesFolder = folder.appendingPathComponent("imagens", isDirectory: true)
            try fileManager.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
            try Data(output.text.utf8).write(to: folder.appendingPathComponent("\(name).md"), options: .atomic)
            for image in output.images {
                try fileManager.copyItem(at: image, to: imagesFolder.appendingPathComponent(image.lastPathComponent))
            }
            return folder
        } catch {
            try? fileManager.removeItem(at: container)
            throw error
        }
    }
}
