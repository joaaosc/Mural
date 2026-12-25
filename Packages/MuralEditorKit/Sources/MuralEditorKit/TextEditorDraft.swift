import Darwin
import Foundation
import MuralKit
import StretchText

/// O texto do editor como arquivos, para passar de um app ao outro: `draft.json` com o Markdown (as linhas `mural-card:` e
/// `mural-colando:` como o documento as tem) e os cartões embutidos, e cada imagem ainda não gravada num arquivo ao lado.
///
/// Quem grava é o Editor do Buvard (`write(_:to:)`); quem lê é o Buvard (`load(from:copyingImagesTo:)`), que entrega o documento à
/// galeria "Colar no Mural". O trabalho com arquivos roda fora do ator principal: só o `Contents` (texto, cartões e imagens soltos
/// do documento) atravessa. A leitura desconfia do que acha: versão desconhecida, nome de arquivo com caminho, link simbólico,
/// marcador que não é UUID, arquivo grande demais, imagens demais ou pesadas demais somadas não passam.
nonisolated public struct TextEditorDraft: Codable, Equatable, Sendable {
    /// Uma imagem do texto, guardada na pasta do rascunho.
    nonisolated public struct Image: Codable, Equatable, Sendable {
        /// O nome do arquivo na pasta do rascunho, sem caminho.
        public var fileName: String
        /// O formato não é um dos que o anexo guarda: o Buvard converte para PNG ao gravar.
        public var needsPNGConversion: Bool

        public init(fileName: String, needsPNGConversion: Bool) {
            self.fileName = fileName
            self.needsPNGConversion = needsPNGConversion
        }
    }

    /// O que impede gravar ou ler um rascunho.
    nonisolated public enum Failure: Error, Equatable {
        /// A pasta do rascunho não existe (já foi colado e apagado, ou o endereço é velho).
        case missing
        /// `draft.json` falta, passa do limite, é um link ou não é um rascunho.
        case unreadable
        /// O rascunho é de uma versão mais nova que este app.
        case newerVersion(Int)
        /// Um nome de arquivo ou marcador não é válido, ou o arquivo de uma imagem falta, é um link ou passa do limite.
        case invalidAttachment(String)
        /// A imagem colada não pôde ser lida para ir junto.
        case unreadableImage
        /// O texto tem mais imagens do que vão de uma vez (`maximumImageCount`).
        case tooManyImages(Int)
        /// As imagens, somadas, passam de `maximumTotalImageBytes`.
        case imagesTooLarge
        /// `draft.json` passaria de `maximumBytes`, que a leitura recusa.
        case textTooLarge

        /// A frase para quem escreveu ou vai colar o texto quando a pessoa pode resolver (tirar imagens); `nil` nas outras falhas.
        public var advice: String? {
            switch self {
            case .tooManyImages(let count):
                String(
                    localized: "O texto tem \(count) imagens; vão até \(TextEditorDraft.maximumImageCount) de uma vez.",
                    bundle: #bundle,
                    comment: "Aviso ao colar no Buvard: imagens demais. Os valores são quantas há no texto e o máximo permitido.")
            case .imagesTooLarge:
                String(
                    localized: "As imagens passam de \(TextEditorDraft.maximumTotalImageBytes / 1_048_576) MB somadas.",
                    bundle: #bundle,
                    comment: "Aviso ao colar no Buvard: as imagens juntas são pesadas demais. O valor é o limite em MB.")
            case .textTooLarge:
                String(
                    localized: "O texto passa de \(TextEditorDraft.maximumBytes / 1_048_576) MB; divida em partes.",
                    bundle: #bundle,
                    comment: "Aviso ao colar no Buvard: o texto é grande demais. O valor é o limite em MB.")
            case .missing, .unreadable, .newerVersion, .invalidAttachment, .unreadableImage:
                nil
            }
        }
    }

    /// A versão que este app grava e entende.
    public static let currentVersion = 1
    /// O nome do arquivo principal na pasta do rascunho.
    public static let fileName = "draft.json"
    /// O maior `draft.json` que se tenta ler.
    public static let maximumBytes = 16 * 1024 * 1024
    /// A maior imagem que vai junto: a mesma do botão Inserir (`TextEditorFileInsertion.maximumBytes`).
    public static let maximumImageBytes = 64 * 1024 * 1024
    /// O teto das imagens somadas de um rascunho: acima disso, a pasta do grupo e a memória do Buvard pesariam demais.
    public static let maximumTotalImageBytes = 128 * 1024 * 1024
    /// Quantas imagens vão num rascunho, no máximo.
    public static let maximumImageCount = 50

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

    /// O texto, os cartões e as imagens de um documento, soltos dele: tirados no ator principal, atravessam para o trabalho com
    /// arquivos em segundo plano. Do lado do Buvard, é o que a leitura devolve para virar documento.
    nonisolated public struct Contents: Sendable {
        public var text: String
        public var embeds: [UUID: EmbeddedCard]
        public var images: [UUID: NoteImagePaste.Source]

        public init(text: String, embeds: [UUID: EmbeddedCard] = [:], images: [UUID: NoteImagePaste.Source] = [:]) {
            self.text = text
            self.embeds = embeds
            self.images = images
        }

        /// O que o documento entrega agora: o texto sem as quebras do fim, só os cartões e as imagens que ele cita.
        @MainActor
        public init(_ document: TextEditorDocument) {
            let text = document.deliverableText
            var embeds: [UUID: EmbeddedCard] = [:]
            for id in NoteImageMarkup.references(in: text).cardIDs {
                if let card = document.embeds[id] { embeds[id] = card }
            }
            var images: [UUID: NoteImagePaste.Source] = [:]
            for line in text.split(separator: "\n") where NoteImageMarkup.isPendingLine(line) {
                if let token = TextEditorDraft.pendingToken(in: line), let source = document.images[token] { images[token] = source }
            }
            self.init(text: text, embeds: embeds, images: images)
        }

        /// O documento com este conteúdo, para a galeria "Colar no Mural".
        @MainActor
        public func makeDocument() -> TextEditorDocument {
            let document = TextEditorDocument()
            document.embeds = embeds
            document.images = images
            document.text = text
            return document
        }
    }

    // MARK: Gravar

    /// Grava o documento na pasta (que precisa existir), no ator principal. Para os testes; o envio do auxiliar grava fora dele
    /// (`EditorOutbox.send(_:)`).
    @MainActor @discardableResult
    public static func write(_ document: TextEditorDocument, to folder: URL) throws -> TextEditorDraft {
        try write(Contents(document), to: folder)
    }

    /// Grava o conteúdo na pasta (que precisa existir): cada imagem num arquivo `<marcador>.<extensão>`, e por último `draft.json`,
    /// para quem lê nunca achar o rascunho pela metade. Mais de `maximumImageCount` imagens, ou mais de `maximumTotalImageBytes`
    /// somadas, não vão.
    ///
    /// Com `skippingUnreadableImages` (o rascunho automático), o texto sempre é gravado: uma imagem de arquivo que sumiu reaproveita
    /// a cópia que `previous` (o rascunho anterior) já tem dela, e a que não se lê ou não cabe nos tetos fica de fora, com a linha
    /// dela (como a ilegível). As que `previous` já guardava vão primeiro e as outras seguem a ordem do texto: no teto, quem sai é
    /// uma imagem nova, nunca uma já guardada. O envio ao Buvard segue estrito.
    @discardableResult
    public static func write(
        _ contents: Contents, to folder: URL, skippingUnreadableImages: Bool = false, reusingFrom previous: URL? = nil
    ) throws -> TextEditorDraft {
        guard skippingUnreadableImages || contents.images.count <= maximumImageCount else {
            throw Failure.tooManyImages(contents.images.count)
        }
        // Lido uma vez: diz que imagens já estavam guardadas e de onde copiar as que sumiram. Só texto não precisa dele.
        let earlier = contents.images.isEmpty ? [:] : previous.flatMap { try? read(from: $0) }?.images ?? [:]
        var draft = TextEditorDraft(text: contents.text)
        for (id, card) in contents.embeds { draft.embeds[id.uuidString] = card }
        var total = 0
        for (token, source) in savingOrder(of: contents, keepingFirst: earlier) {
            // Só no rascunho automático: o envio já recusou acima mais imagens do que cabem.
            guard draft.images.count < maximumImageCount else { break }
            // O teto somado vale antes de gravar: a imagem que não cabe nem chega à pasta (num disco quase cheio, gravá-la à toa
            // poderia falhar e levar o texto junto).
            let budget = maximumTotalImageBytes - total
            var stored: (image: Image, bytes: Int)?
            do {
                stored = try store(source, token: token, in: folder, budget: budget)
            } catch Failure.unreadableImage where skippingUnreadableImages {
                stored = nil
            }
            if stored == nil, skippingUnreadableImages, let previous, let old = earlier[token.uuidString] {
                // A origem sumiu, não se lê ou cresceu além do que cabe: a cópia que o rascunho anterior guardou ainda pode caber.
                stored = try reuse(old, from: previous, in: folder, budget: budget)
            }
            guard let stored else {
                guard skippingUnreadableImages else { throw Failure.imagesTooLarge }
                continue
            }
            total += stored.bytes
            draft.images[token.uuidString] = stored.image
        }
        if skippingUnreadableImages {
            draft.text = removingOrphanPendingLines(from: draft.text, keeping: Set(draft.images.keys.compactMap(UUID.init(uuidString:))))
        }
        let data = try JSONEncoder().encode(draft)
        // A leitura recusa draft.json acima do teto: gravá-lo faria o rascunho voltar vazio e levaria o anterior junto.
        guard data.count <= maximumBytes else { throw Failure.textTooLarge }
        try data.write(to: folder.appending(path: fileName), options: .atomic)
        return draft
    }

    /// Copia para `folder` a imagem que o rascunho anterior guardou, se ainda está lá, se lê e cabe em `budget`.
    private static func reuse(_ old: Image, from previous: URL, in folder: URL, budget: Int) throws -> (image: Image, bytes: Int)? {
        guard let file = plainFile(named: old.fileName, in: previous), file.size <= min(maximumImageBytes, budget) else { return nil }
        // Se a cópia falhar, a gravação inteira é recusada para manter a imagem no rascunho anterior.
        try FileManager.default.copyItem(at: file.url, to: folder.appending(path: old.fileName))
        return (old, file.size)
    }

    /// As imagens na ordem de guardar: primeiro as que o rascunho anterior já tinha, depois as outras na ordem do texto.
    private static func savingOrder(
        of contents: Contents, keepingFirst earlier: [String: Image]
    ) -> [(key: UUID, value: NoteImagePaste.Source)] {
        // Com uma imagem ou nenhuma não há o que ordenar, e o texto (às vezes longo) não precisa ser percorrido de novo.
        guard contents.images.count > 1 else { return Array(contents.images) }
        let tokens = contents.text.split(separator: "\n").compactMap(pendingToken(in:))
        let position = Dictionary(zip(tokens, tokens.indices), uniquingKeysWith: { first, _ in first })
        func rank(_ token: UUID) -> (Int, Int) { (earlier[token.uuidString] == nil ? 1 : 0, position[token] ?? .max) }
        return contents.images.sorted { rank($0.key) < rank($1.key) }
    }

    /// Grava a imagem na pasta se ela cabe em `budget`, o que sobra do teto somado; `nil`, sem gravar nada, quando não cabe.
    private static func store(
        _ source: NoteImagePaste.Source, token: UUID, in folder: URL, budget: Int
    ) throws -> (image: Image, bytes: Int)? {
        let data: Data
        let fileExtension: String
        let converts: Bool
        switch source {
        case .file(let url):
            guard let bytes = try readFile(at: url, budget: budget) else { return nil }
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
        guard !data.isEmpty, data.count <= maximumImageBytes, isPlainFileName(name) else { throw Failure.unreadableImage }
        guard data.count <= budget else { return nil }
        try data.write(to: folder.appending(path: name), options: .atomic)
        return (Image(fileName: name, needsPNGConversion: converts), data.count)
    }

    /// Os bytes de um arquivo, com o acesso de sandbox aberto só durante a leitura; `nil`, sem ler, se o tamanho passa de
    /// `budget`. Recusa links simbólicos, arquivos especiais e arquivos que crescem além do limite.
    private static func readFile(at url: URL, budget: Int, maximum: Int = TextEditorDraft.maximumImageBytes) throws -> Data? {
        guard url.isFileURL else { throw Failure.unreadableImage }
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 as CInt }
            return open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard descriptor >= 0 else { throw Failure.unreadableImage }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 0 else {
            throw Failure.unreadableImage
        }
        guard info.st_size <= Int64(maximum) else { throw Failure.unreadableImage }
        guard info.st_size <= Int64(budget) else { return nil }
        let size = Int(info.st_size)
        guard let data = try? handle.read(upToCount: size + 1), data.count == size else {
            throw Failure.unreadableImage
        }
        return data
    }

    // MARK: Ler

    /// Lê o rascunho da pasta e as imagens dele fora do ator principal (é o que o Buvard chama). Com `destination`, as imagens são
    /// copiadas para lá e o conteúdo aponta para as cópias: apagar a pasta do rascunho não tira as imagens de um colar depois.
    @concurrent
    public static func load(from folder: URL, copyingImagesTo destination: URL? = nil) async throws -> Contents {
        try read(from: folder).contents(in: folder, copyingImagesTo: destination)
    }

    /// Lê `draft.json` da pasta, conferindo versão, marcadores, nomes de arquivo e a quantidade de imagens.
    public static func read(from folder: URL) throws -> TextEditorDraft {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { throw Failure.missing }
        let url = folder.appending(path: fileName, directoryHint: .notDirectory)
        guard let data = try? readFile(at: url, budget: maximumBytes, maximum: maximumBytes)
        else { throw Failure.unreadable }
        guard let draft = try? JSONDecoder().decode(TextEditorDraft.self, from: data) else { throw Failure.unreadable }
        guard draft.version >= 1 else { throw Failure.unreadable }
        guard draft.version <= currentVersion else { throw Failure.newerVersion(draft.version) }
        guard draft.images.count <= maximumImageCount else { throw Failure.tooManyImages(draft.images.count) }
        for key in draft.embeds.keys where UUID(uuidString: key) == nil { throw Failure.invalidAttachment(key) }
        for (key, image) in draft.images {
            guard UUID(uuidString: key) != nil, isPlainFileName(image.fileName) else { throw Failure.invalidAttachment(key) }
        }
        return draft
    }

    /// Tira do texto as linhas `mural-colando:` cujo marcador não tem imagem: sem a imagem elas virariam texto cru no editor e um
    /// girador eterno no cartão do Buvard.
    static func removingOrphanPendingLines(from text: String, keeping tokens: Set<UUID>) -> String {
        var result = text
        for line in text.split(separator: "\n") where NoteImageMarkup.isPendingLine(line) {
            if let token = pendingToken(in: line), !tokens.contains(token) {
                result = NoteImageMarkup.replacingPending(token, with: "", in: result) ?? result
            }
        }
        return result
    }

    /// O documento do rascunho, com as imagens lidas da pasta, no ator principal. Para os testes; o Buvard lê por
    /// `load(from:copyingImagesTo:)`.
    @MainActor
    public func makeDocument(in folder: URL) throws -> TextEditorDocument {
        try contents(in: folder).makeDocument()
    }

    /// O conteúdo do rascunho, com as imagens da pasta: as que o anexo guarda ficam como arquivo (`.file`), as outras vão para a
    /// memória para a conversão. Uma imagem que falta, é link simbólico, passa do limite ou estoura o teto somada às outras faz a
    /// leitura falhar, em vez de colar o texto sem ela. Tudo é conferido antes de copiar qualquer arquivo para `destination`.
    public func contents(in folder: URL, copyingImagesTo destination: URL? = nil, skippingUnreadableImages: Bool = false) throws -> Contents
    {
        var embeds: [UUID: EmbeddedCard] = [:]
        for (key, card) in self.embeds {
            guard let id = UUID(uuidString: key) else { continue }
            // Rascunho de versão antiga pode trazer artista, capa e cores do Apple Music: nada disso volta a ser gravado.
            if case .music(let music) = card {
                embeds[id] = .music(SharedFieldPolicy.strippingLegacyCatalogMetadata(from: music))
            } else {
                embeds[id] = card
            }
        }
        var found: [(token: UUID, image: Image, url: URL, size: Int)] = []
        var total = 0
        for (key, image) in self.images {
            guard let token = UUID(uuidString: key), let file = Self.plainFile(named: image.fileName, in: folder),
                file.size <= Self.maximumImageBytes
            else {
                if skippingUnreadableImages { continue }
                throw Failure.invalidAttachment(key)
            }
            if total + file.size > Self.maximumTotalImageBytes {
                if skippingUnreadableImages { continue }
                throw Failure.imagesTooLarge
            }
            total += file.size
            found.append((token, image, file.url, file.size))
        }
        if let destination, found.contains(where: { !$0.image.needsPNGConversion }) {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        }
        var images: [UUID: NoteImagePaste.Source] = [:]
        for item in found {
            if item.image.needsPNGConversion {
                guard let data = try? Self.readFile(at: item.url, budget: item.size), data.count == item.size else {
                    if skippingUnreadableImages { continue }
                    throw Failure.invalidAttachment(item.token.uuidString)
                }
                images[item.token] = .needsPNGConversion(data)
            } else if let destination {
                let copy = destination.appending(path: item.image.fileName)
                try? FileManager.default.removeItem(at: copy)
                do {
                    try FileManager.default.copyItem(at: item.url, to: copy)
                } catch {
                    if skippingUnreadableImages { continue }
                    throw error
                }
                guard Self.plainFile(named: item.image.fileName, in: destination)?.size == item.size else {
                    try? FileManager.default.removeItem(at: copy)
                    if skippingUnreadableImages { continue }
                    throw Failure.invalidAttachment(item.token.uuidString)
                }
                images[item.token] = .file(copy)
            } else {
                images[item.token] = .file(item.url)
            }
        }
        let kept = skippingUnreadableImages ? Self.removingOrphanPendingLines(from: text, keeping: Set(images.keys)) : text
        return Contents(text: kept, embeds: embeds, images: images)
    }

    // MARK: Interno

    /// O marcador de uma linha `![…](mural-colando:<TOKEN>)`.
    fileprivate static func pendingToken(in line: Substring) -> UUID? {
        guard let image = MarkdownImage.parse(line), NoteImageMarkup.isPendingSource(image.source) else { return nil }
        return UUID(uuidString: String(image.source.dropFirst("mural-colando:".count)))
    }

    /// Só um nome, sem pasta nem volta (`..`), e não escondido.
    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.contains(":") && !name.hasPrefix(".")
            && name.utf8.count <= 255
    }

    /// O arquivo comum com esse nome na pasta e o tamanho dele; `nil` se o nome não é simples, se falta, se está vazio ou se não é um
    /// arquivo comum (um link simbólico levaria a leitura para fora da pasta do rascunho).
    static func plainFile(named name: String, in folder: URL) -> (url: URL, size: Int)? {
        guard isPlainFileName(name) else { return nil }
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink == false, values.isRegularFile == true,
            let size = values.fileSize, size > 0
        else { return nil }
        return (url, size)
    }
}
