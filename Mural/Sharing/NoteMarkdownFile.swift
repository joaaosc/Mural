import Foundation
import MuralKit

/// O texto Markdown de uma nota e as imagens dela que vão junto (arquivos de `Items/`). Só `String` e `URL` cruzam para fora do
/// ator principal.
struct NoteMarkdownOutput: Sendable, Equatable {
    let text: String
    let images: [URL]
    var hasUnresolvedAttachments = false
    /// Nome sanitizado da subpasta de imagens usada no Markdown e criada no disco ao exportar.
    var imagesFolderName: String = NoteMarkdownFile.imagesFolderName
}

/// Os formatos de exportação de uma nota em arquivo.
enum NoteExportFormat: Sendable {
    case markdown
    case pdf
}

nonisolated struct MarkdownAttachmentError: PortugueseLocalizedError {
    let name: String

    var errorDescription: String? {
        String(localized: "Há um anexo indisponível em “\(name)”. Verifique a nota e tente novamente.")
    }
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
        imagesFolderName: String = NoteMarkdownFile.imagesFolderName, isAllowed: @escaping @MainActor () -> Bool = { true }
    ) async -> NoteMarkdownOutput {
        let folderName = BoardName.sanitized(imagesFolderName, fallback: NoteMarkdownFile.imagesFolderName)
        let completed = await NoteMarkdownCards.completedMusic(in: item, using: music, isAllowed: isAllowed)
        func resolved(_ card: EmbeddedCard) -> EmbeddedCard {
            guard case .music(let snapshot) = card, let full = completed[snapshot] else { return card }
            return .music(full)
        }
        let allowedImages = Set(item.assetFileNames)
        var missingImage = false
        var images: [URL] = []
        let text = NoteMarkdownExport.markdown(
            for: item,
            cardLine: { NoteMarkdownCards.line(for: resolved($0), title: $1) },
            imagePath: { name in
                guard includingImages else { return nil }
                guard allowedImages.contains(name), let url = model.noteImageURL(named: name) else {
                    missingImage = true
                    return nil
                }
                if !images.contains(url) { images.append(url) }
                return "\(folderName)/\(name)"
            },
            musicLine: { snapshot in
                guard let full = completed[snapshot] else { return nil }
                return NoteMarkdownCards.line(for: .music(full), title: full.title)
            },
            inlineCardText: { NoteMarkdownCards.inlineText(for: resolved($0), title: $1) })
        return NoteMarkdownOutput(
            text: text, images: images, hasUnresolvedAttachments: missingImage || NoteMarkdownExport.hasUnresolvedAttachments(in: item),
            imagesFolderName: folderName)
    }

    static func combined(_ outputs: [NoteMarkdownOutput]) -> NoteMarkdownOutput {
        var seen: Set<URL> = []
        return NoteMarkdownOutput(
            text: outputs.map(\.text).joined(separator: "\n---\n\n"),
            images: outputs.flatMap(\.images).filter { seen.insert($0).inserted },
            hasUnresolvedAttachments: outputs.contains(where: \.hasUnresolvedAttachments),
            imagesFolderName: outputs.first?.imagesFolderName ?? imagesFolderName)
    }

    /// Grava o resultado numa pasta nova da pasta temporária: `Nome.md`, ou, com imagens, a pasta `Nome/` com `Nome.md` e
    /// `<imagesFolderName>/`. Qualquer falha apaga o que foi criado.
    /// - Returns: o arquivo ou a pasta; quem recebe apaga a pasta que o contém (`MuralExport-<uuid>`).
    nonisolated static func write(_ output: NoteMarkdownOutput, name: String) throws -> URL {
        if !output.images.isEmpty { return try writeFolder([(name, output)], name: name) }
        guard !output.hasUnresolvedAttachments else { throw MarkdownAttachmentError(name: name) }
        let fileManager = FileManager.default
        let container = fileManager.temporaryDirectory.appendingPathComponent("MuralExport-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: container, withIntermediateDirectories: true)
            let file = container.appendingPathComponent("\(BoardName.sanitized(name)).md", isDirectory: false)
            try Data(output.text.utf8).write(to: file, options: .atomic)
            return file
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
            let folder = container.appendingPathComponent(BoardName.sanitized(name), isDirectory: true)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            var usedNames: Set<String> = []
            var copiedImages: [URL: URL] = [:]
            for note in notes {
                try Task.checkCancellation()
                guard !note.output.hasUnresolvedAttachments else { throw MarkdownAttachmentError(name: note.name) }
                let fileName = uniqueName(BoardName.sanitized(note.name), among: &usedNames)
                try Data(note.output.text.utf8).write(to: folder.appendingPathComponent("\(fileName).md"), options: .atomic)
                let folderName = note.output.imagesFolderName
                guard folderName == BoardName.sanitized(folderName) else { throw CocoaError(.fileWriteInvalidFileName) }
                let imagesFolder = folder.appendingPathComponent(folderName, isDirectory: true)
                for image in note.output.images {
                    let destination = imagesFolder.appendingPathComponent(image.lastPathComponent)
                    if copiedImages[destination] == image { continue }
                    guard copiedImages[destination] == nil, isAvailable(image) else { throw MarkdownAttachmentError(name: note.name) }
                    try fileManager.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
                    try fileManager.copyItem(at: image, to: destination)
                    guard isAvailable(destination) else { throw MarkdownAttachmentError(name: note.name) }
                    copiedImages[destination] = image
                }
            }
            return folder
        } catch {
            try? fileManager.removeItem(at: container)
            throw error
        }
    }

    @concurrent
    nonisolated static func hasMissingImages(_ images: [URL]) async -> Bool {
        !images.allSatisfy(isAvailable)
    }

    private nonisolated static func isAvailable(_ image: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: image.path) else { return false }
        return attributes[.type] as? FileAttributeType == .typeRegular && ((attributes[.size] as? NSNumber)?.intValue ?? 0) > 0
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
