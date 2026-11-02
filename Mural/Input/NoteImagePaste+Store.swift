import MuralKit

extension NoteImagePaste {
    /// Grava a imagem em `Items/` (ainda sem citar) fora do Main Actor.
    static func store(_ source: Source, with model: BoardModel) async -> NoteAttachment? {
        switch source {
        case .file(let url):
            return await model.prepareNoteImage(fileAt: url)
        case .data(let data, let fileExtension):
            return await model.prepareNoteImage(data: data, fileExtension: fileExtension)
        case .needsPNGConversion(let data):
            guard let png = await PasteboardImporter.pngData(from: data) else { return nil }
            return await model.prepareNoteImage(data: png, fileExtension: "png")
        }
    }
}
