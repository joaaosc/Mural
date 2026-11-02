import Foundation
import MuralKit
import StretchText

/// O texto do editor como arquivos, para passar de um app ao outro: `draft.json` com o Markdown (as linhas `mural-card:` e
/// `mural-colando:` como o documento as tem) e os cartões embutidos, e cada imagem ainda não gravada num arquivo ao lado.
///
/// Quem grava é o Editor do Mural (`write(_:to:)`); quem lê é o Mural (`read(from:)` e `makeDocument(in:)`), que entrega o
/// documento à galeria "Colar no Mural". A leitura desconfia do que acha: versão desconhecida, nome de arquivo com caminho,
/// marcador que não é UUID ou arquivo grande demais não passam.
nonisolated public struct TextEditorDraft: Codable, Equatable, Sendable {
    /// Uma imagem do texto, guardada na pasta do rascunho.
    nonisolated public struct Image: Codable, Equatable, Sendable {
        /// O nome do arquivo na pasta do rascunho, sem caminho.
        public var fileName: String
        /// O formato não é um dos que o anexo guarda: o Mural converte para PNG ao gravar.
        public var needsPNGConversion: Bool

        public init(fileName: String, needsPNGConversion: Bool) {
            self.fileName = fileName
            self.needsPNGConversion = needsPNGConversion
        }
    }

    /// O que impede gravar ou ler um rascunho.
    nonisolated public enum Failure: Error, Equatable {
        /// `draft.json` falta, passa do limite ou não é um rascunho.
        case unreadable
        /// O rascunho é de uma versão mais nova que este app.
        case newerVersion(Int)
        /// Um nome de arquivo ou marcador não é válido, ou o arquivo de uma imagem falta.
        case invalidAttachment(String)
        /// A imagem colada não pôde ser lida para ir junto.
        case unreadableImage
    }

    /// A versão que este app grava e entende.
    public static let currentVersion = 1
    /// O nome do arquivo principal na pasta do rascunho.
    public static let fileName = "draft.json"
    /// O maior `draft.json` que se tenta ler.
    public static let maximumBytes = 16 * 1024 * 1024
    /// A maior imagem que vai junto: a mesma do botão Inserir (`TextEditorFileInsertion.maximumBytes`).
    public static let maximumImageBytes = 64 * 1024 * 1024

    public var version: Int
    /// O Markdown do texto, sem as quebras do fim (`TextEditorDocument.deliverableText`).
    public var text: String
    /// Os cartões embutidos citados no texto, pelo `uuidString` da linha `mural-card:`.
    public var embeds: [String: EmbeddedCard]
    /// As imagens citadas no texto, pelo `uuidString` do marcador da linha `mural-colando:`.
    public var images: [String: Image]

    public init(text: String, embeds: [String: EmbeddedCard] = [:], images: [String: Image] = [:]) {
        self.version = Self.currentVersion
        self.text = text
        self.embeds = embeds
        self.images = images
    }

    // MARK: Gravar

    /// Grava o documento na pasta (que precisa existir): só os cartões e as imagens que o texto cita, cada imagem num arquivo
    /// `<marcador>.<extensão>`, e por último `draft.json`, para quem lê nunca achar o rascunho pela metade.
    @MainActor @discardableResult
    public static func write(_ document: TextEditorDocument, to folder: URL) throws -> TextEditorDraft {
        let text = document.deliverableText
        let references = NoteImageMarkup.references(in: text)
        var draft = TextEditorDraft(text: text)
        for id in references.cardIDs {
            if let card = document.embeds[id] { draft.embeds[id.uuidString] = card }
        }
        for line in text.split(separator: "\n") where NoteImageMarkup.isPendingLine(line) {
            guard let token = pendingToken(in: line), let source = document.images[token] else { continue }
            draft.images[token.uuidString] = try store(source, token: token, in: folder)
        }
        let data = try JSONEncoder().encode(draft)
        try data.write(to: folder.appending(path: fileName), options: .atomic)
        return draft
    }

    private static func store(_ source: NoteImagePaste.Source, token: UUID, in folder: URL) throws -> Image {
        let data: Data
        let fileExtension: String
        let converts: Bool
        switch source {
        case .file(let url):
            guard let bytes = readFile(at: url) else { throw Failure.unreadableImage }
            data = bytes
            switch NoteImagePaste.source(data: bytes, fileExtension: url.pathExtension) {
            case .data(_, let kept):
                fileExtension = kept
                converts = false
            case .file, .needsPNGConversion:
                fileExtension = "img"
                converts = true
            }
        case .data(let bytes, let kept):
            data = bytes
            fileExtension = kept
            converts = false
        case .needsPNGConversion(let bytes):
            data = bytes
            fileExtension = "img"
            converts = true
        }
        let name = "\(token.uuidString).\(fileExtension)"
        try data.write(to: folder.appending(path: name), options: .atomic)
        return Image(fileName: name, needsPNGConversion: converts)
    }

    /// Os bytes de um arquivo colado, com o acesso de sandbox aberto só durante a leitura; `nil` se falta ou passa do limite.
    private static func readFile(at url: URL) -> Data? {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= maximumImageBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    // MARK: Ler

    /// Lê `draft.json` da pasta, conferindo versão, marcadores e nomes de arquivo.
    public static func read(from folder: URL) throws -> TextEditorDraft {
        let url = folder.appending(path: fileName)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= maximumBytes, let data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        guard let draft = try? JSONDecoder().decode(TextEditorDraft.self, from: data) else { throw Failure.unreadable }
        guard draft.version <= currentVersion else { throw Failure.newerVersion(draft.version) }
        for key in draft.embeds.keys where UUID(uuidString: key) == nil { throw Failure.invalidAttachment(key) }
        for (key, image) in draft.images {
            guard UUID(uuidString: key) != nil, isPlainFileName(image.fileName) else { throw Failure.invalidAttachment(key) }
        }
        return draft
    }

    /// O documento do rascunho, com as imagens lidas da pasta: as que o anexo guarda ficam como arquivo (`.file`), as outras vão
    /// para a memória para a conversão. Uma imagem que falta ou passa do limite faz a leitura falhar, em vez de colar o texto sem ela.
    @MainActor
    public func makeDocument(in folder: URL) throws -> TextEditorDocument {
        let document = TextEditorDocument()
        var embeds: [UUID: EmbeddedCard] = [:]
        for (key, card) in self.embeds {
            if let id = UUID(uuidString: key) { embeds[id] = card }
        }
        var images: [UUID: NoteImagePaste.Source] = [:]
        for (key, image) in self.images {
            guard let token = UUID(uuidString: key), Self.isPlainFileName(image.fileName) else {
                throw Failure.invalidAttachment(key)
            }
            let url = folder.appending(path: image.fileName)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size > 0, size <= Self.maximumImageBytes else { throw Failure.invalidAttachment(key) }
            if image.needsPNGConversion {
                guard let data = try? Data(contentsOf: url) else { throw Failure.invalidAttachment(key) }
                images[token] = .needsPNGConversion(data)
            } else {
                images[token] = .file(url)
            }
        }
        document.embeds = embeds
        document.images = images
        document.text = text
        return document
    }

    // MARK: Interno

    /// O marcador de uma linha `![…](mural-colando:<TOKEN>)`.
    private static func pendingToken(in line: Substring) -> UUID? {
        guard let image = MarkdownImage.parse(line), NoteImageMarkup.isPendingSource(image.source) else { return nil }
        return UUID(uuidString: String(image.source.dropFirst("mural-colando:".count)))
    }

    /// Só um nome, sem pasta nem volta (`..`), e não escondido.
    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.hasPrefix(".") && name.count <= 255
    }
}
