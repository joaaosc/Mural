import Darwin
import Foundation
import ImageIO
import MuralKit
import UniformTypeIdentifiers

/// Lê imagens e contatos (`.vcf`) escolhidos no painel do Finder para cartões Nota e Post-it.
///
/// Os bytes são lidos na hora, com o acesso de sandbox aberto só durante a leitura: a imagem fica na memória até ir para um mural, e
/// até lá o acesso ao arquivo já teria acabado. Um arquivo que não dá para ler (grande demais, danificado, de outro tipo que o painel
/// deixou passar) é contado em `failures`, e os outros seguem.
enum TextEditorFileInsertion {
    /// O que entra no editor, na ordem dos arquivos.
    enum Piece: Sendable {
        case image(NoteImagePaste.Source)
        case contacts([ContactDraft])
    }

    /// O que a leitura achou.
    struct Reading: Sendable {
        var pieces: [Piece] = []
        var failures = 0
    }

    /// Os tipos que o painel do Finder deixa escolher.
    static let allowedTypes: [UTType] = [.image, .vCard]
    /// Só contatos, para o item Contato… do menu.
    static let contactTypes: [UTType] = [.vCard]
    /// Maior arquivo que se tenta ler, em bytes: a imagem fica inteira na memória até ser colada num mural.
    nonisolated static let maximumBytes = 64 * 1024 * 1024

    static func read(_ urls: [URL]) async -> Reading {
        var reading = Reading()
        for url in urls {
            if let piece = piece(from: await load(url)) {
                reading.pieces.append(piece)
            } else {
                reading.failures += 1
            }
        }
        return reading
    }

    // MARK: Interno

    private struct LoadedFile: Sendable {
        let data: Data
        let fileExtension: String
        let isContact: Bool
    }

    /// Fora do ator principal: um arquivo que está só no iCloud leva o tempo de baixar. Leitura limitada para evitar OOM em links simbólicos ou arquivos que crescem.
    @concurrent
    private nonisolated static func load(_ url: URL) async -> LoadedFile? {
        guard url.isFileURL else { return nil }
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 as CInt }
            return open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
            info.st_size > 0, info.st_size <= Int64(maximumBytes),
            let data = try? handle.read(upToCount: maximumBytes + 1),
            !data.isEmpty, data.count <= maximumBytes
        else { return nil }
        let fileExtension = url.pathExtension.lowercased()
        let isContact = UTType(filenameExtension: fileExtension)?.conforms(to: .vCard) ?? false
        guard isContact || isImage(data) else { return nil }
        return LoadedFile(data: data, fileExtension: fileExtension, isContact: isContact)
    }

    private nonisolated static func isImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    private static func piece(from file: LoadedFile?) -> Piece? {
        guard let file else { return nil }
        guard file.isContact else { return .image(NoteImagePaste.source(data: file.data, fileExtension: file.fileExtension)) }
        let drafts = ContactVCardReader.drafts(fromVCard: file.data)
        return drafts.isEmpty ? nil : .contacts(drafts)
    }
}
