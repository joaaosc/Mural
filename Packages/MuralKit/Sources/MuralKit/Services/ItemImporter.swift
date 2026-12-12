import Foundation
import MuralBook
import UniformTypeIdentifiers
import os

/// Copia conteúdo colado ou arrastado para a pasta de itens e cria o cartão correspondente.
///
/// A cópia é feita na hora porque o sandbox só libera o arquivo de origem
/// durante o paste/drop; depois disso o caminho original pode não abrir mais.
public struct ItemImporter: Sendable {
    public let itemsDirectory: URL
    private var fileManager: FileManager { .default }

    public init(itemsDirectory: URL) {
        self.itemsDirectory = itemsDirectory
    }

    /// URL do arquivo guardado para um cartão.
    public func fileURL(for item: BoardItem) -> URL? {
        guard let name = item.fileName else { return nil }
        return itemsDirectory.appendingPathComponent(name)
    }

    /// Importa um arquivo do disco: copia para a pasta de itens e devolve o cartão. Pasta e arquivo de tipo que o mural não mostra
    /// (zip, planilha, app...) não são copiados: viram referência ao original (`makeFileReference(at:parentID:)`).
    public func importFile(at source: URL, parentID: UUID? = nil) throws -> BoardItem {
        guard fileManager.fileExists(atPath: source.path) else { throw ImportError.fileNotFound(source) }
        // Antes da conferência de pasta: o Livros guarda o `.epub` como pasta, e ela também vira livro.
        if ContentClassifier.kind(forFileAt: source) == .book { return try importBook(at: source, parentID: parentID) }
        // Symlink resolvido antes de ler o tipo: o atalho de uma pasta não é um arquivo.
        let resolved = source.standardizedFileURL.resolvingSymlinksInPath()
        let isDirectory = (try? resolved.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        guard !isDirectory, let kind = ContentClassifier.kind(forFileAt: source) else {
            // Referência só para arquivo durável: um temporário (pasta de entrega de outro app) some e o cartão ficaria vazio.
            if Self.isInTemporaryDirectory(resolved) { throw ImportError.unsupportedType(source.pathExtension) }
            return makeFileReference(at: source, parentID: parentID)
        }
        if kind == .text {
            return try importTextFile(at: source, title: source.deletingPathExtension().lastPathComponent, parentID: parentID)
        }
        let id = UUID()
        let fileName = "\(id.uuidString).\(source.pathExtension.lowercased())"
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
        // O resolvido: `copyItem` copia um atalho como atalho, e o pacote portátil recusa atalho dentro do mural.
        try fileManager.copyItem(at: resolved, to: itemsDirectory.appendingPathComponent(fileName))

        var item = BoardItem(
            id: id,
            kind: kind,
            title: source.deletingPathExtension().lastPathComponent,
            parentID: parentID,
            fileName: fileName
        )
        if kind == .image {
            item.imageMetadata = ImageInspector.inspect(itemsDirectory.appendingPathComponent(fileName))
        }
        return item
    }

    /// Importa um livro EPUB como cartão `.book`: um arquivo compactado (copiado) ou a PASTA `.epub` que o app Livros guarda (empacotada
    /// num arquivo só, sem compressão, porque `Items/` só aceita arquivo comum). Em `Items/<UUID>.epub` fica sempre um zip.
    ///
    /// O livro só entra depois de aberto com `EpubPackage`; se qualquer passo falhar, o arquivo parcial é apagado. O título é o do
    /// livro, ou o nome do arquivo quando o livro não tem um.
    /// - Throws: `ImportError.protectedBook` (DRM), `.fixedLayoutBook` (layout fixo), `.unreadableBook` (zip ou EPUB inválido, ou
    ///   acima dos tetos) e `.fileNotFound`.
    public func importBook(at source: URL, title: String? = nil, parentID: UUID? = nil) throws -> BoardItem {
        guard fileManager.fileExists(atPath: source.path) else { throw ImportError.fileNotFound(source) }
        let resolved = source.standardizedFileURL.resolvingSymlinksInPath()
        let isDirectory = (try? resolved.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let id = UUID()
        let fileName = "\(id.uuidString).epub"
        let destination = itemsDirectory.appendingPathComponent(fileName)
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
        do {
            if isDirectory {
                try ZipArchive.writeStored(folder: resolved, to: destination)
            } else {
                try fileManager.copyItem(at: resolved, to: destination)  // o arquivo apontado, não o atalho
            }
            let package: EpubPackage
            do {
                package = try EpubPackage(archive: ZipArchive(url: destination))
            } catch {
                throw ImportError.unreadableBook(String(describing: error))
            }
            if package.isProtected { throw ImportError.protectedBook }
            if package.isFixedLayout { throw ImportError.fixedLayoutBook }
            // O título dado, o do livro ou, sem nenhum, o nome do arquivo.
            let metadataTitle = package.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bookTitle =
                [title, metadataTitle].compactMap { $0 }.first { !$0.isEmpty } ?? source.deletingPathExtension().lastPathComponent
            return BoardItem(
                id: id, kind: .book, title: String(bookTitle.prefix(BoardImportNormalizer.maximumTitleCharacters)),
                parentID: parentID, fileName: fileName)
        } catch let error as ImportError {
            try? fileManager.removeItem(at: destination)
            throw error
        } catch {
            try? fileManager.removeItem(at: destination)
            throw ImportError.unreadableBook(String(describing: error))
        }
    }

    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Referência")

    private static func isInTemporaryDirectory(_ url: URL) -> Bool {
        let roots = [FileManager.default.temporaryDirectory, URL(fileURLWithPath: NSTemporaryDirectory())]
            .map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
        return roots.contains { url.path == $0 || url.path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }

    /// Cartão que aponta para o arquivo ou a pasta sem copiá-lo: nome, tamanho e tipo do alvo, mais o marcador de acesso e o caminho
    /// deste Mac (partes locais, `SharedFieldPolicy`).
    ///
    /// O marcador com escopo de segurança precisa ser criado enquanto o acesso de sandbox à origem está aberto: o painel de abrir, o
    /// ⌘V e o soltar já o dão durante a importação. Se a criação falhar, o cartão nasce com `bookmark == nil` e o caminho fica só
    /// informativo (sem marcador, a sandbox não deixa abrir o alvo depois).
    public func makeFileReference(at source: URL, parentID: UUID? = nil) -> BoardItem {
        let values = try? source.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
        let isDirectory = values?.isDirectory == true
        var bookmark: Data?
        do {
            bookmark = try source.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            // Nunca em silêncio: sem marcador o cartão não abre o alvo, e o registro diz por quê.
            Self.logger.error("Marcador não criado para \(source.path, privacy: .private): \(error.localizedDescription)")
        }
        let reference = FileReferenceInfo(
            displayName: fileManager.displayName(atPath: source.path),
            byteCount: isDirectory ? nil : values?.fileSize.map(Int64.init),
            typeIdentifier: values?.contentType?.identifier,
            isDirectory: isDirectory,
            bookmark: bookmark,
            path: source.path)
        return BoardItem(kind: .fileReference, title: reference.displayName, parentID: parentID, fileReference: reference)
    }

    /// Imports a file with an explicit uniform type. This keeps providers with
    /// opaque temporary names from being classified by a suffix alone.
    public func importFile(
        at source: URL,
        contentTypeIdentifier: String,
        title: String? = nil,
        parentID: UUID? = nil
    ) throws -> BoardItem {
        guard fileManager.fileExists(atPath: source.path) else { throw ImportError.fileNotFound(source) }
        let resolvedSource = source.standardizedFileURL.resolvingSymlinksInPath()
        guard let type = UTType(identifier: contentTypeIdentifier, allowUndeclared: false),
            let kind = ContentClassifier.kind(for: type),
            let fileExtension = ContentClassifier.preferredFileExtension(for: type)
        else { throw ImportError.unsupportedType(contentTypeIdentifier) }
        if kind == .book { return try importBook(at: resolvedSource, title: title, parentID: parentID) }
        let resolved = try Self.regularFileURL(for: resolvedSource)
        if kind == .text {
            return try importTextFile(at: resolved, title: title ?? source.deletingPathExtension().lastPathComponent, parentID: parentID)
        }

        let id = UUID()
        let fileName = "\(id.uuidString).\(fileExtension.lowercased())"
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
        let destination = itemsDirectory.appendingPathComponent(fileName)
        do {
            try fileManager.copyItem(at: resolved, to: destination)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }

        var item = BoardItem(
            id: id,
            kind: kind,
            title: title ?? source.deletingPathExtension().lastPathComponent,
            parentID: parentID,
            fileName: fileName
        )
        if kind == .image { item.imageMetadata = ImageInspector.inspect(destination) }
        return item
    }

    /// Guarda dados em memória (por exemplo, uma imagem copiada de outro app) como arquivo.
    public func importData(
        _ data: Data, fileExtension: String, kind: ItemKind, title: String, parentID: UUID? = nil
    ) throws -> BoardItem {
        let id = UUID()
        let fileName = "\(id.uuidString).\(fileExtension.lowercased())"
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
        let destination = itemsDirectory.appendingPathComponent(fileName)
        try data.write(to: destination, options: .atomic)
        var item = BoardItem(id: id, kind: kind, title: title, parentID: parentID, fileName: fileName)
        if kind == .image { item.imageMetadata = ImageInspector.inspect(destination) }
        return item
    }

    /// Guarda uma imagem colada numa nota como `<UUID>.<extensão>` em `Items/` e lê o tamanho.
    /// Se os dados não forem uma imagem legível, o arquivo gravado é apagado.
    public func importNoteImage(data: Data, fileExtension: String) throws -> NoteAttachment {
        let (fileName, destination) = try noteImageDestination(fileExtension: fileExtension)
        try data.write(to: destination, options: .atomic)
        return try readAttachment(fileName: fileName, at: destination, extension: fileExtension)
    }

    /// Copia um arquivo de imagem do disco para `Items/` como anexo de nota.
    public func importNoteImage(fileAt url: URL) throws -> NoteAttachment {
        guard fileManager.fileExists(atPath: url.path) else { throw ImportError.fileNotFound(url) }
        guard ContentClassifier.kind(forFileAt: url) == .image else { throw ImportError.unsupportedType(url.pathExtension) }
        // Antes de copiar, como em `importFile(at:)`: pasta (ou atalho para pasta) com nome de imagem seria copiada inteira para
        // `Items/` e só depois recusada pela leitura. Atalho quebrado já cai no `fileNotFound` acima (`fileExists` segue o atalho).
        let resolved = try Self.regularFileURL(for: url)
        let (fileName, destination) = try noteImageDestination(fileExtension: url.pathExtension)
        try fileManager.copyItem(at: resolved, to: destination)
        return try readAttachment(fileName: fileName, at: destination, extension: url.pathExtension)
    }

    private static func regularFileURL(for source: URL) throws -> URL {
        let resolved = source.standardizedFileURL.resolvingSymlinksInPath()
        guard (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
            throw ImportError.unsupportedType(source.pathExtension)
        }
        return resolved
    }

    private func noteImageDestination(fileExtension: String) throws -> (name: String, url: URL) {
        let fileName = "\(UUID().uuidString).\(fileExtension.lowercased())"
        guard NoteImageMarkup.isAttachmentName(fileName) else { throw ImportError.unsupportedType(fileExtension) }
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true)
        return (fileName, itemsDirectory.appendingPathComponent(fileName))
    }

    private func readAttachment(fileName: String, at url: URL, extension fileExtension: String) throws -> NoteAttachment {
        guard let metadata = ImageInspector.inspect(url), metadata.pixelWidth > 0, metadata.pixelHeight > 0 else {
            try? fileManager.removeItem(at: url)
            throw ImportError.unsupportedType(fileExtension)
        }
        return NoteAttachment(fileName: fileName, pixelWidth: metadata.pixelWidth, pixelHeight: metadata.pixelHeight)
    }

    private func importTextFile(at url: URL, title: String, parentID: UUID?) throws -> BoardItem {
        let text = try Self.readText(at: url)
        var item = try importText(text, parentID: parentID)
        item.title = title
        // O título vem do arquivo. Um cabeçalho Markdown continua fazendo parte da nota.
        if item.kind == .text { item.text = text }
        return item
    }

    /// Transforma texto colado em post-it, lista ou nota, pelo classificador.
    public func importText(_ text: String, parentID: UUID? = nil) throws -> BoardItem {
        try importText(text, as: ContentClassifier.kind(forText: text), parentID: parentID)
    }

    /// Transforma texto no tipo escolhido: `.sticky`, `.checklist` ou `.text` (nota em
    /// Markdown). Na nota, um título `# Assim` na primeira linha vira o título do cartão
    /// e sai do corpo, para não aparecer duas vezes.
    public func importText(_ text: String, as kind: ItemKind, parentID: UUID? = nil) throws -> BoardItem {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ImportError.emptyText }
        switch kind {
        case .checklist:
            let doc = ChecklistParser.parse(trimmed)
            return BoardItem(kind: .checklist, title: doc.title, parentID: parentID, checklist: doc)
        case .sticky:
            return BoardItem(
                kind: .sticky, title: ContentClassifier.title(forText: trimmed), parentID: parentID, text: trimmed,
                stickyColor: .yellow)
        default:
            if let (title, body) = Self.leadingHeading(of: trimmed) {
                return BoardItem(kind: .text, title: title, parentID: parentID, text: body.isEmpty ? nil : body)
            }
            return BoardItem(
                kind: .text, title: ContentClassifier.title(forText: trimmed), parentID: parentID, text: trimmed)
        }
    }

    /// Título `#` a `######` na primeira linha e o resto do texto, sem as linhas em branco do começo.
    public static func leadingHeading(of text: String) -> (title: String, body: String)? {
        let lines = text.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let first = lines[0].trimmingCharacters(in: .whitespaces)
        let level = first.prefix { $0 == "#" }.count
        guard (1...6).contains(level), first.dropFirst(level).first?.isWhitespace == true else { return nil }
        var title = first.dropFirst(level).trimmingCharacters(in: .whitespaces)
        // Sequência de fechamento (`# Título ##`), como no Markdown.
        if let closing = title.range(of: #"\s+#+$"#, options: .regularExpression) { title.removeSubrange(closing) }
        guard !title.isEmpty else { return nil }
        let body = lines.count > 1 ? String(lines[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (title, body)
    }

    /// Lê um arquivo de texto detectando a codificação pela marca de ordem de bytes;
    /// sem marca reconhecida, usa Latin-1, que aceita qualquer sequência de bytes.
    static func readText(at url: URL) throws -> String {
        var encoding = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &encoding) { return text }
        let data = try Data(contentsOf: url)
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    /// Apaga o arquivo guardado de um cartão, se houver. Erro de arquivo ausente é ignorado.
    public func removeFile(of item: BoardItem) {
        guard let url = fileURL(for: item) else { return }
        try? fileManager.removeItem(at: url)
    }

    /// Um dia: a idade mínima de um arquivo sem cartão para `sweep(keeping:minimumAge:now:)` apagá-lo.
    public static let orphanMinimumAge: TimeInterval = 24 * 60 * 60

    /// Apaga de `Items/` os arquivos que nenhum cartão cita (`cited`) e que não mudaram há pelo menos `minimumAge`.
    ///
    /// É a rede de segurança para o que a limpeza normal (a fila de remoção do `BoardModel`) não alcançou: o app encerrado no
    /// meio, uma gravação presa na saída, um cartão apagado em outro Mac. A idade mínima protege o que ainda não chegou ao cartão:
    /// uma importação em andamento, um arquivo que o iCloud ainda está entregando, um nome citado por um campo que esta versão não
    /// conhece. A idade conta pela data mais recente entre a do conteúdo e a dos atributos do arquivo, porque copiar um arquivo
    /// mantém a data do conteúdo do original, mas não a dos atributos.
    ///
    /// Só entram arquivos comuns, não ocultos e com nome simples (sem `/`, `\`, `..` e sem começar por `.`). Subpastas, atalhos
    /// e uma pasta que não existe ficam como estão. A exceção é a cópia provisória de um arquivo vindo do iCloud
    /// (`.<UUID>.partial`): oculta, ela sobra quando o app cai no meio da cópia e nenhum cartão a cita nunca.
    /// - Returns: os nomes apagados, em ordem alfabética.
    @discardableResult
    public func sweep(keeping cited: Set<String>, minimumAge: TimeInterval = orphanMinimumAge, now: Date = .now) -> [String] {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isSymbolicLinkKey, .isHiddenKey, .contentModificationDateKey, .attributeModificationDateKey,
        ]
        // Sem `.skipsHiddenFiles`, para ver as cópias provisórias; os outros ocultos saem pelo `isHidden` abaixo.
        guard let urls = try? fileManager.contentsOfDirectory(at: itemsDirectory, includingPropertiesForKeys: Array(keys)) else {
            return []
        }

        var removed: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            guard !cited.contains(name), let values = try? url.resourceValues(forKeys: keys),
                Self.isPartialCopy(name) || (LinkPreviewFiles.isSafeFileName(name) && values.isHidden != true),
                values.isRegularFile == true, values.isSymbolicLink != true
            else { continue }
            let dates = [values.contentModificationDate, values.attributeModificationDate].compactMap { $0 }
            guard let changed = dates.max(), now.timeIntervalSince(changed) >= minimumAge,
                (try? fileManager.removeItem(at: url)) != nil
            else { continue }
            removed.append(name)
        }
        return removed.sorted()
    }

    /// O nome da cópia provisória que a sincronização grava antes de dar o nome final: `.<UUID>.partial`.
    private static func isPartialCopy(_ name: String) -> Bool {
        name.hasPrefix(".") && name.hasSuffix(".partial") && UUID(uuidString: String(name.dropFirst().dropLast(8))) != nil
    }

    /// Apaga um arquivo de `Items/` pelo nome. Só nomes simples: sem barra, `..` nem vazio.
    public func removeFile(named name: String) {
        guard !name.isEmpty, name != ".", !name.contains("/"), !name.contains("..") else { return }
        try? fileManager.removeItem(at: itemsDirectory.appendingPathComponent(name))
    }
}
