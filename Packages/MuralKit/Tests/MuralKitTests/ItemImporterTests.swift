import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MuralKit

@Suite("Importação de conteúdo")
struct ItemImporterTests {
    private func makeImporter() -> ItemImporter {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MuralKitImport-\(UUID().uuidString)/Items")
        return ItemImporter(itemsDirectory: dir)
    }

    /// Pasta fora de `temporaryDirectory`: referência só vale para arquivo durável (`ItemImporter.importFile`).
    private func durableDirectory() throws -> URL {
        let dir = URL.cachesDirectory.appendingPathComponent("MuralKitImport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Gera um PNG 16×16 metade vermelho, metade branco, para testar metadados e paleta.
    private func makeTestPNG(in directory: URL) throws -> URL {
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height where y < height / 2 {
            for x in 0..<width {
                let i = (y * width + x) * 4
                pixels[i + 1] = 0
                pixels[i + 2] = 0  // vermelho puro
            }
        }
        let image = try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(
                CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return try #require(context.makeImage())
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("teste.png")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    @Test("Imagem é copiada, ganha metadados e paleta")
    func importsImage() throws {
        let importer = makeImporter()
        let source = try makeTestPNG(in: importer.itemsDirectory.deletingLastPathComponent().appendingPathComponent("src"))
        let item = try importer.importFile(at: source)
        #expect(item.kind == .image)
        #expect(item.title == "teste")
        let copied = try #require(importer.fileURL(for: item))
        #expect(FileManager.default.fileExists(atPath: copied.path))
        let meta = try #require(item.imageMetadata)
        #expect(meta.pixelWidth == 16 && meta.pixelHeight == 16)
        #expect(meta.fileSizeBytes > 0)
        #expect(meta.palette.count == 2)
        #expect(meta.palette[0].red > 0.9 && meta.palette[0].green > 0.9)  // branco primeiro (mais claro)
        #expect(meta.palette[1].red > 0.9 && meta.palette[1].green < 0.1)  // vermelho depois
        importer.removeFile(of: item)
        #expect(!FileManager.default.fileExists(atPath: copied.path))
    }

    @Test("Arquivo inexistente lança erro; extensão desconhecida vira referência ao original, sem cópia")
    func errors() throws {
        let importer = makeImporter()
        #expect(throws: ImportError.fileNotFound(URL(fileURLWithPath: "/nada/aqui.png"))) {
            try importer.importFile(at: URL(fileURLWithPath: "/nada/aqui.png"))
        }
        let dir = try durableDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let weird = dir.appendingPathComponent("x.zzz")
        try Data().write(to: weird)
        let reference = try importer.importFile(at: weird)
        #expect(reference.kind == .fileReference && reference.fileName == nil)
        #expect(reference.fileReference?.path == weird.path)
        #expect(throws: ImportError.emptyText) { try importer.importText("   \n") }
    }

    @Test("Arquivo .txt vira nota com o nome do arquivo como título")
    func importsTextFile() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("mooonlight.txt")
        try String(repeating: "Uma ideia por linha. ", count: 20).write(to: url, atomically: true, encoding: .utf8)
        let item = try importer.importFile(at: url)
        #expect(item.kind == .text)
        #expect(item.title == "mooonlight")
        #expect(item.fileName == nil)
    }

    @Test("Tipo explícito de texto guarda o conteúdo no cartão e não em Items/")
    func importsExplicitTextFile() throws {
        let importer = makeImporter()
        let source = importer.itemsDirectory.deletingLastPathComponent().appendingPathComponent("rascunho.dat")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        let contents = String(repeating: "Texto importado. ", count: 20)
        try contents.write(to: source, atomically: true, encoding: .utf8)

        let item = try importer.importFile(at: source, contentTypeIdentifier: UTType.plainText.identifier)

        #expect(item.kind == .text)
        #expect(item.text == contents)
        #expect(item.fileName == nil)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: importer.itemsDirectory.path)) == nil)
    }

    @Test("Texto colado preserva o corpo e só muda de tipo com pedido explícito")
    func importsPastedText() throws {
        let importer = makeImporter()
        for text in ["Comprar tinta", "Obra\n- cimento\n- areia", "Só um item\n- pão", "1. a\n2. b"] {
            let card = try importer.importText(text)
            #expect(card.kind == .text && card.text == text)
        }
        let sticky = try importer.importText("Comprar tinta", as: .sticky)
        #expect(sticky.kind == .sticky && sticky.stickyColor == .yellow)
        let list = try importer.importText("Obra\n- cimento\n- areia", as: .checklist)
        #expect(list.kind == .checklist)
        #expect(list.checklist?.sections.first?.entries.count == 2)
    }

    @Test("Zip vira referência com nome, tamanho, tipo e marcador; nada é copiado para Items/")
    func zipBecomesReference() throws {
        let importer = makeImporter()
        let dir = try durableDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let zip = dir.appendingPathComponent("Relatório.zip")
        try Data(repeating: 7, count: 1_234).write(to: zip)

        let item = try importer.importFile(at: zip)
        let reference = try #require(item.fileReference)
        #expect(item.kind == .fileReference && item.fileName == nil && importer.fileURL(for: item) == nil)
        #expect(item.title == reference.displayName)
        #expect(reference.displayName.hasPrefix("Relatório"))
        #expect(reference.byteCount == 1_234)
        #expect(reference.typeIdentifier == UTType.zip.identifier)
        #expect(!reference.isDirectory && !reference.isMissing)
        #expect(reference.bookmark != nil)
        #expect(!FileManager.default.fileExists(atPath: importer.itemsDirectory.path), "nada foi copiado")
    }

    @Test("Arquivo desconhecido em temporaryDirectory não vira referência (some); fora dele, vira")
    func temporaryFileIsNotReferenced() throws {
        let importer = makeImporter()
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MuralTmp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let durable = try durableDirectory()
        defer {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: durable)
        }
        let inTemporary = temporary.appendingPathComponent("a.zzz")
        let outside = durable.appendingPathComponent("a.zzz")
        try Data([1]).write(to: inTemporary)
        try Data([1]).write(to: outside)

        #expect(throws: ImportError.self) { try importer.importFile(at: inTemporary) }
        #expect(throws: ImportError.self) { try importer.importFile(at: temporary) }
        #expect(try importer.importFile(at: outside).kind == .fileReference)
    }

    @Test("Pasta vira referência marcada como pasta, sem tamanho")
    func folderBecomesReference() throws {
        let importer = makeImporter()
        let dir = try durableDirectory()
        let folder = dir.appendingPathComponent("Projeto", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let item = try importer.importFile(at: folder)
        #expect(item.kind == .fileReference)
        #expect(item.fileReference?.isDirectory == true)
        #expect(item.fileReference?.byteCount == nil)
        #expect(item.fileReference?.displayName == "Projeto")
    }

    @Test("Áudio é copiado para Items/ como o vídeo e vira cartão de áudio")
    func audioIsCopied() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let recording = dir.appendingPathComponent("Gravação.m4a")
        try Data([0, 1, 2, 3]).write(to: recording)

        let item = try importer.importFile(at: recording)
        #expect(item.kind == .audio)
        #expect(item.title == "Gravação")
        #expect(item.fileName?.hasSuffix(".m4a") == true)
        #expect(FileManager.default.fileExists(atPath: try #require(importer.fileURL(for: item)).path))
    }

    @Test("Atalho (link simbólico) para uma imagem guarda em Items/ o arquivo apontado, não o atalho")
    func symlinkToImageCopiesTarget() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = try makeTestPNG(in: dir.appendingPathComponent("src"))
        let link = dir.appendingPathComponent("atalho.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let item = try importer.importFile(at: link)
        #expect(item.kind == .image && item.title == "atalho")
        let stored = try #require(importer.fileURL(for: item))
        // O pacote portátil recusa atalho dentro do mural: o que fica em Items/ é um arquivo comum.
        let values = try stored.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        #expect(values.isSymbolicLink == false && values.isRegularFile == true)
        #expect(try Data(contentsOf: stored) == Data(contentsOf: target))
    }

    @Test("Importação com tipo explícito copia o alvo do symlink")
    func explicitImportOfSymlinkCopiesTarget() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = try makeTestPNG(in: dir.appendingPathComponent("src"))
        let link = dir.appendingPathComponent("atalho.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let item = try importer.importFile(at: link, contentTypeIdentifier: UTType.png.identifier)
        let stored = try #require(importer.fileURL(for: item))
        let values = try stored.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])

        #expect(item.kind == .image)
        #expect(values.isSymbolicLink == false && values.isRegularFile == true)
        #expect(try Data(contentsOf: stored) == Data(contentsOf: target))
    }

    @Test("Atalho para imagem anexado à nota guarda o arquivo apontado")
    func symlinkNoteImageCopiesTarget() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = try makeTestPNG(in: dir.appendingPathComponent("src"))
        let link = dir.appendingPathComponent("atalho.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let attachment = try importer.importNoteImage(fileAt: link)
        let stored = importer.itemsDirectory.appendingPathComponent(attachment.fileName)
        let values = try stored.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        #expect(values.isSymbolicLink == false && values.isRegularFile == true)
        #expect(try Data(contentsOf: stored) == Data(contentsOf: target))
    }

    @Test("Atalho para uma PASTA anexado à nota é recusado sem copiar nada para Items/")
    func symlinkToFolderNoteImageIsRefusedBeforeCopying() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        let folder = dir.appendingPathComponent("pasta")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Um arquivo ilegível dentro: copiar a pasta inteira falharia com erro de cópia (e deixaria sobra), não com o erro de tipo.
        let locked = folder.appendingPathComponent("fechado.txt")
        try Data([1]).write(to: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }
        let link = dir.appendingPathComponent("atalho.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)

        #expect(throws: ImportError.unsupportedType("png")) { try importer.importNoteImage(fileAt: link) }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: importer.itemsDirectory.path)) ?? []
        #expect(left.isEmpty, "nada foi copiado para Items/")
    }

    @Test("Atalho quebrado anexado à nota dá arquivo não encontrado")
    func brokenSymlinkNoteImageIsFileNotFound() throws {
        let importer = makeImporter()
        let dir = importer.itemsDirectory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("quebrado.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("sumiu.png"))

        #expect(throws: ImportError.fileNotFound(link)) { try importer.importNoteImage(fileAt: link) }
        #expect(!FileManager.default.fileExists(atPath: importer.itemsDirectory.path), "nada foi criado em Items/")
    }

    @Test("Dados em memória são gravados como arquivo")
    func importsData() throws {
        let importer = makeImporter()
        let item = try importer.importData(Data([1, 2, 3]), fileExtension: "MOV", kind: .video, title: "Clipe")
        #expect(item.fileName?.hasSuffix(".mov") == true)
        #expect(FileManager.default.fileExists(atPath: importer.fileURL(for: item)!.path))
    }

    /// Lê a pasta de assets real do usuário, se existir; não versiona nada.
    @Test(
        "Todos os arquivos suportados da pasta de assets importam",
        .enabled(if: FileManager.default.fileExists(atPath: ItemImporterTests.assetsPath)))
    func importsRealAssets() throws {
        let importer = makeImporter()
        let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: Self.assetsPath), includingPropertiesForKeys: nil)
            .filter { ContentClassifier.kind(forFileAt: $0) != nil }
        #expect(!urls.isEmpty)
        for url in urls {
            let item = try importer.importFile(at: url)
            if item.kind == .image { #expect(item.imageMetadata?.pixelWidth ?? 0 > 0, "\(url.lastPathComponent)") }
            if item.kind.storesFile { #expect(FileManager.default.fileExists(atPath: importer.fileURL(for: item)!.path)) }
        }
        try? FileManager.default.removeItem(at: importer.itemsDirectory.deletingLastPathComponent())
    }

    static let assetsPath = NSString(string: "~/Pictures/Assets").expandingTildeInPath
}
