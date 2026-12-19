import Foundation
import MuralKit
import StretchText
import SwiftUI
import UniformTypeIdentifiers

/// A prévia e o arquivo passam pela mesma conversão. Só o escritor precisa ler as fotos.
nonisolated struct EditorMarkdownExport: Sendable {
    let contents: TextEditorDraft.Contents
    let maxPixelWidth: Int?

    var name: String {
        BoardName.sanitized(
            ContentClassifier.title(forText: contents.text), fallback: String(localized: "Nota", bundle: #bundle))
    }

    /// Verdadeiro quando o texto realmente gera arquivos na pasta `images/` (mesma segmentação de `render`, ignorando blocos de código).
    var hasExportedImages: Bool {
        TextSegmenter.segment(contents.text).segments.contains { segment in
            guard segment.kind == .image, let image = MarkdownImage.parse(segment.text),
                NoteImageMarkup.isPendingSource(image.source),
                let id = UUID(uuidString: String(image.source.dropFirst("mural-colando:".count)))
            else { return false }
            return contents.images[id] != nil
        }
    }

    @concurrent
    func preview() async throws -> String {
        try render { _, _ in "png" }
    }

    func fileWrapper() throws -> FileWrapper {
        var files: [String: FileWrapper] = [:]
        var budget = TextEditorDraft.maximumTotalImageBytes
        let markdown = try render { id, source in
            guard files.count < TextEditorDraft.maximumImageCount else { throw TextEditorDraft.Failure.imagesTooLarge }
            let image = try EditorMarkdownImage.encode(source, maxPixelWidth: maxPixelWidth, budget: budget)
            budget -= image.data.count
            files["\(id.uuidString).\(image.fileExtension)"] = FileWrapper(regularFileWithContents: image.data)
            return image.fileExtension
        }
        let file = FileWrapper(regularFileWithContents: Data(markdown.utf8))
        guard !files.isEmpty else { return file }
        return FileWrapper(directoryWithFileWrappers: [
            "\(name).md": file, "images": FileWrapper(directoryWithFileWrappers: files),
        ])
    }

    private func render(imageExtension: (UUID, NoteImagePaste.Source) throws -> String) throws -> String {
        var names: [UUID: String] = [:]
        var text = ""
        for segment in TextSegmenter.segment(contents.text).segments {
            try Task.checkCancellation()
            guard segment.kind == .image, let image = MarkdownImage.parse(segment.text),
                NoteImageMarkup.isPendingSource(image.source)
            else {
                text += segment.text
                continue
            }
            guard let id = UUID(uuidString: String(image.source.dropFirst("mural-colando:".count))),
                let source = contents.images[id]
            else { throw TextEditorDraft.Failure.unreadableImage }
            if names[id] == nil {
                names[id] = try "\(id.uuidString).\(imageExtension(id, source))"
            }
            guard let name = names[id] else { throw TextEditorDraft.Failure.unreadableImage }
            text += segment.text.replacingOccurrences(of: image.source, with: name)
                .replacingOccurrences(of: "![Colando imagem…]", with: "![\(NoteImageMarkup.defaultAlt)]")
        }
        let attachments = contents.embeds.map { id, card in
            NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: id), pixelWidth: 0, pixelHeight: 0, card: card)
        }
        let note = BoardItem(kind: .text, title: "", text: text, attachments: attachments)
        let validNames = Set(names.values)
        guard !NoteMarkdownExport.hasUnresolvedAttachments(in: note),
            Set(NoteImageMarkup.referencedFileNames(in: text)).isSubset(of: validNames)
        else { throw TextEditorDraft.Failure.unreadable }
        return NoteMarkdownExport.markdown(
            for: note,
            cardLine: { card, title in
                let label = Self.label(card, title)
                if case .reminder(let reminder) = card { return (reminder.isCompleted ? "- [x] " : "- [ ] ") + label }
                return "> " + label
            }, imagePath: { validNames.contains($0) ? "images/\($0)" : nil },
            inlineCardText: { Self.label($0, $1) })
    }

    private static func label(_ card: EmbeddedCard, _ title: String) -> String {
        let caption = NoteMarkdownExport.escaped(title)
        let destination: URL?
        switch card {
        case .link(let link): destination = WebLink.removingCredentials(from: link.url)
        case .music(let music):
            destination = music.url.flatMap { ExternalURLPolicy.isAppleMusicWebLink($0) ? WebLink.removingCredentials(from: $0) : nil }
        case .contact, .reminder: destination = nil
        }
        var text = "**\(EditorCardWording.kindName(of: card))** · "
        if let destination {
            let safe = WebLink.removingTrackingParameters(from: destination)
            text += "[\(caption)](\(NoteMarkdownExport.linkDestination(for: safe)))"
        } else {
            text += caption
        }
        // Contatos saem só pelo nome, sem telefone ou e-mail.
        if case .music(let music) = card, let artist = music.subtitle, !artist.isEmpty {
            text += " — " + NoteMarkdownExport.escaped(artist)
        }
        return text
    }
}

final class EditorMarkdownFile: WritableDocument {
    static let writableContentTypes: [UTType] = [.markdown, .folder]
    let export: EditorMarkdownExport

    init(_ export: EditorMarkdownExport) { self.export = export }

    func snapshot(contentType: UTType) async throws -> sending EditorMarkdownExport { export }

    nonisolated func writer(configuration: sending WriteConfiguration) -> sending FileWrapperDocumentWriter<EditorMarkdownExport> {
        FileWrapperDocumentWriter(configuration) { export, _ in try export.fileWrapper() }
    }
}
