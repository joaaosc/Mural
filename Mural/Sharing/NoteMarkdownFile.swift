import Foundation
import MuralKit

/// O texto Markdown de uma nota e as imagens dela que vão junto (arquivos de `Items/`). Só `String` e `URL` cruzam para fora do
/// ator principal.
struct NoteMarkdownOutput: Sendable, Equatable {
    let text: String
    let images: [URL]
    /// Nome sanitizado da subpasta de imagens usada no Markdown e criada no disco ao exportar.
    var imagesFolderName: String = NoteMarkdownFile.imagesFolderName
}

/// Os formatos de exportação de uma nota em arquivo.
enum NoteExportFormat: Sendable {
    case markdown
    case pdf
}

enum NoteMarkdownFile {
    /// Nome localizado e sanitizado da subpasta de imagens criada junto com uma nota exportada em Markdown.
    nonisolated static var imagesFolderName: String {
        BoardName.sanitized(
            String(
                localized: "imagens",
                comment: "Nome da subpasta de imagens criada junto com uma nota exportada em Markdown (sem barras nem dois-pontos)."))
    }

    /// O texto Markdown de `item`, com as músicas pobres completadas pelo catálogo. Com `includingImages`, as imagens da nota viram
    /// `<pasta de imagens>/<nome>` e entram em `images`; sem ele, só o texto alternativo (para copiar como texto).
    @MainActor
    static func output(
        for item: BoardItem, model: BoardModel, music: any MusicProviding, includingImages: Bool,
        imagesFolderName: String = NoteMarkdownFile.imagesFolderName
    ) async -> NoteMarkdownOutput {
        let folderName = BoardName.sanitized(imagesFolderName, fallback: NoteMarkdownFile.imagesFolderName)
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
                return "\(folderName)/\(name)"
            })
        return NoteMarkdownOutput(text: text, images: images, imagesFolderName: folderName)
    }

    /// Grava o resultado numa pasta nova da pasta temporária: `Nome.md`, ou, com imagens, a pasta `Nome/` com `Nome.md` e
    /// `<imagesFolderName>/`. Qualquer falha apaga o que foi criado.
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
            let imagesFolder = folder.appendingPathComponent(output.imagesFolderName, isDirectory: true)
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

    /// Grava várias notas numa pasta nova da pasta temporária: `name/` com um `<Título>.md` por nota e, se alguma tem imagens, uma
    /// subpasta de imagens só, com cada arquivo copiado uma vez. Nomes repetidos (sem diferenciar maiúsculas) ganham " 2", " 3"… na ordem.
    /// Qualquer falha apaga o que foi criado.
    /// - Parameter directory: onde nasce `MuralExport-<uuid>`; só os testes mudam o padrão (a pasta temporária).
    /// - Returns: a pasta; quem recebe apaga a pasta que a contém (`MuralExport-<uuid>`).
    nonisolated static func writeFolder(
        _ notes: [(name: String, output: NoteMarkdownOutput)], name: String,
        in directory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        let fileManager = FileManager.default
        let container = directory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        do {
            let folder = container.appendingPathComponent(name, isDirectory: true)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            var usedNames: Set<String> = []
            var copiedImages: Set<String> = []
            for note in notes {
                let fileName = uniqueName(note.name, among: &usedNames)
                try Data(note.output.text.utf8).write(to: folder.appendingPathComponent("\(fileName).md"), options: .atomic)
                let folderName = note.output.imagesFolderName
                let imagesFolder = folder.appendingPathComponent(folderName, isDirectory: true)
                for image in note.output.images
                where copiedImages.insert("\(folderName)/\(image.lastPathComponent)").inserted {
                    try fileManager.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
                    try fileManager.copyItem(at: image, to: imagesFolder.appendingPathComponent(image.lastPathComponent))
                }
            }
            return folder
        } catch {
            try? fileManager.removeItem(at: container)
            throw error
        }
    }

    /// `name`, ou `name 2`, `name 3`… se ele (sem diferenciar maiúsculas nem a forma do acento) já foi usado; registra o escolhido.
    private nonisolated static func uniqueName(_ name: String, among used: inout Set<String>) -> String {
        var candidate = name
        var number = 2
        while !used.insert(candidate.precomposedStringWithCanonicalMapping.lowercased()).inserted {
            candidate = "\(name) \(number)"
            number += 1
        }
        return candidate
    }
}
