import AppKit
import Foundation
import MuralKit
import Testing
import UniformTypeIdentifiers

@testable import Mural

@Suite("Imagens coladas em notas")
@MainActor
struct NoteImagePasteTests {
    // MARK: Apoio

    private func makeBitmap() -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 6).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func pngData() -> Data { makeBitmap().representation(using: .png, properties: [:])! }
    private func tiffData() -> Data { makeBitmap().tiffRepresentation! }
    private func jpegData() -> Data { makeBitmap().representation(using: .jpeg, properties: [:])! }

    private func withPasteboard(_ body: (NSPasteboard) throws -> Void) rethrows {
        let pasteboard = NSPasteboard(name: .init("mural-teste-\(UUID().uuidString)"))
        pasteboard.clearContents()
        defer {
            pasteboard.clearContents()
            pasteboard.releaseGlobally()
        }
        try body(pasteboard)
    }

    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralNoteImage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeReady(_ session: BoardWindowSession) async throws {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        // O alvo é o último pedido de rolagem da sessão (sem pedido, a origem).
        let target = session.zoom.scrollRequest?.point ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
    }

    private func fileExists(_ name: String, model: BoardModel) -> Bool {
        let item = BoardItem(kind: .image, title: "", fileName: name)
        return model.fileURL(for: item).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    // MARK: Leitura

    /// Imagem assimétrica 8×6 com 4 quadrantes distintos para comprovar direção de rotação e espelhamento EXIF:
    /// topo-esq vermelho, topo-dir verde, baixo-esq azul, baixo-dir amarelo.
    private func makeQuadrantCGImage(withAlpha: Bool = false) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Em CGContext, y=0 fica embaixo e y=3..6 fica no topo.
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 3, width: 4, height: 3))
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.fill(CGRect(x: 4, y: 3, width: 4, height: 3))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 3))
        context.setFillColor(red: 1, green: 1, blue: 0, alpha: withAlpha ? 0.5 : 1)
        context.fill(CGRect(x: 4, y: 0, width: 4, height: 3))
        return try #require(context.makeImage())
    }

    private func dominantChannel(in bitmap: NSBitmapImageRep, x: Int, y: Int) -> String {
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return "?" }
        let r = color.redComponent > 0.5
        let g = color.greenComponent > 0.5
        let b = color.blueComponent > 0.5
        switch (r, g, b) {
        case (true, false, false): return "R"
        case (false, true, false): return "G"
        case (false, false, true): return "B"
        case (true, true, false): return "Y"
        default: return "?"
        }
    }

    @Test("Conversão para PNG aplica corretamente rotação e espelhamento nas 8 orientações EXIF e remove GPS", arguments: 1...8)
    func conversionAppliesAllExifOrientationsAndStripsGPS(orientation: Int) async throws {
        let photo = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(photo, UTType.tiff.identifier as CFString, 1, nil))
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 37.3318, kCGImagePropertyGPSLongitude: -122.0312],
        ]
        CGImageDestinationAddImage(destination, try makeQuadrantCGImage(withAlpha: true), props as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        let png = try #require(await PasteboardImporter.pngData(from: photo as Data))
        let image = try #require(NSBitmapImageRep(data: png))
        let swaps = (5...8).contains(orientation)
        #expect(image.pixelsWide == (swaps ? 6 : 8))
        #expect(image.pixelsHigh == (swaps ? 8 : 6))

        // Em NSBitmapImageRep, (x: 0, y: 0) é topo-esquerdo.
        let tl = dominantChannel(in: image, x: 1, y: 1)
        let tr = dominantChannel(in: image, x: image.pixelsWide - 2, y: 1)
        let bl = dominantChannel(in: image, x: 1, y: image.pixelsHigh - 2)
        let br = dominantChannel(in: image, x: image.pixelsWide - 2, y: image.pixelsHigh - 2)
        let expected: (String, String, String, String) =
            switch orientation {
            case 1: ("R", "G", "B", "Y")
            case 2: ("G", "R", "Y", "B")
            case 3: ("Y", "B", "G", "R")
            case 4: ("B", "Y", "R", "G")
            case 5: ("R", "B", "G", "Y")
            case 6: ("B", "R", "Y", "G")
            case 7: ("Y", "G", "B", "R")
            case 8: ("G", "Y", "R", "B")
            default: ("?", "?", "?", "?")
            }
        #expect((tl, tr, bl, br) == expected)

        // O PNG gerado preserva canal alfa e não carrega dicionário GPS da origem.
        #expect(image.hasAlpha)
        let outSource = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let outProps = CGImageSourceCopyPropertiesAtIndex(outSource, 0, nil) as? [CFString: Any]
        #expect(outProps?[kCGImagePropertyGPSDictionary] == nil)

        // O recorte do detalhe recebe os pixels já orientados, sem passar pela conversão de Data.
        guard orientation == 1 else { return }
        let source = try #require(CGImageSourceCreateWithData(photo, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] != nil)
        let pixels = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let cutout = try #require(await PasteboardImporter.pngData(from: pixels))
        let output = try #require(CGImageSourceCreateWithData(cutout as CFData, nil))
        let metadata = try #require(CGImageSourceCopyPropertiesAtIndex(output, 0, nil) as? [CFString: Any])
        #expect(metadata[kCGImagePropertyGPSDictionary] == nil)
        let bitmap = try #require(NSBitmapImageRep(data: cutout))
        #expect(bitmap.pixelsWide == pixels.width && bitmap.pixelsHigh == pixels.height)
        let alpha = try #require(bitmap.colorAt(x: 6, y: 4)?.alphaComponent)
        #expect(abs(alpha - 0.5) < 0.01)
    }

    @Test("Conversão recusa imagem acima do teto de pixels antes de decodificar")
    func conversionRejectsOversizedImageBeforeDecoding() async {
        #expect(PasteboardImporter.allowsPixelDimensions(width: 10_000, height: 10_000))
        #expect(PasteboardImporter.allowsPixelDimensions(width: 30_000, height: 30_000) == false)
        #expect(PasteboardImporter.allowsPixelDimensions(width: 0, height: 100) == false)

        // Cabeçalho PNG sintético declarando 30.000 × 30.000 px: ImageIO lê o IHDR e a guarda recusa antes da decodificação.
        let oversizedHeaderPNG = Self.syntheticPNGHeader(width: 30_000, height: 30_000)
        let converted = await PasteboardImporter.pngData(from: oversizedHeaderPNG)
        #expect(converted == nil)
    }

    private static func syntheticPNGHeader(width: UInt32, height: UInt32) -> Data {
        func crc32(_ bytes: Data) -> UInt32 {
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in bytes {
                crc ^= UInt32(byte)
                for _ in 0..<8 {
                    crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : (crc >> 1)
                }
            }
            return ~crc
        }
        func chunk(type: String, payload: Data) -> Data {
            var result = Data()
            var len = UInt32(payload.count).bigEndian
            result.append(Data(bytes: &len, count: 4))
            let typeData = Data(type.utf8)
            var crcInput = typeData
            crcInput.append(payload)
            result.append(crcInput)
            var crc = crc32(crcInput).bigEndian
            result.append(Data(bytes: &crc, count: 4))
            return result
        }
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var ihdr = Data()
        var w = width.bigEndian
        var h = height.bigEndian
        ihdr.append(Data(bytes: &w, count: 4))
        ihdr.append(Data(bytes: &h, count: 4))
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])  // 8-bit RGBA
        data.append(chunk(type: "IHDR", payload: ihdr))
        data.append(chunk(type: "IEND", payload: Data()))
        return data
    }

    @Test("Foto JPEG EXIF 6 colada diretamente na nota preserva os bytes originais e usa proporção orientada")
    func directJpegExif6PasteKeepsOrientedDimensionsAndOriginalBytes() async throws {
        let photo = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(photo, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, try makeQuadrantCGImage(), [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let originalBytes = photo as Data

        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let model = try #require(session.model)

        let attachment = try #require(
            await session.prepareNoteImages([.data(originalBytes, fileExtension: "jpg")], for: id).first ?? nil)
        // Origem é 8×6 com EXIF 6 -> exibição em pé é 6×8 (proporção 3:4).
        #expect(attachment.pixelWidth == 6)
        #expect(attachment.pixelHeight == 8)
        let storedURL = try #require(model.noteImageURL(named: attachment.fileName))
        #expect(try Data(contentsOf: storedURL) == originalBytes)
        await session.handleWindowWillClose()
    }

    @Test("PNG vira dados png")
    func png() {
        withPasteboard { board in
            let data = pngData()
            board.setData(data, forType: .png)
            let pieces = NoteImagePaste.read(from: board)
            guard case .image(.data(let read, let ext))? = pieces?.first, pieces?.count == 1 else {
                Issue.record("esperava .data png")
                return
            }
            #expect(read == data)
            #expect(ext == "png")
        }
    }

    @Test("O endereço sozinho não fornece imagem e não impede a leitura de bytes locais")
    func mixedImageAndURL() throws {
        try withPasteboard { board in
            board.setString("https://example.invalid/capa.png", forType: .URL)
            #expect(NoteImagePaste.imageRepresentation(on: board) == nil)
            board.setData(pngData(), forType: .png)
            let bytes = try #require(NoteImagePaste.imageRepresentation(on: board))
            let bitmap = try #require(NSBitmapImageRep(data: bytes))
            #expect(bitmap.pixelsWide == 8 && bitmap.pixelsHigh == 6)
        }
    }

    @Test("TIFF pede conversão")
    func tiff() {
        withPasteboard { board in
            board.setData(tiffData(), forType: .tiff)
            guard case .image(.needsPNGConversion)? = NoteImagePaste.read(from: board)?.first else {
                Issue.record("esperava conversão")
                return
            }
        }
    }

    @Test("JPEG vira dados jpg")
    func jpeg() {
        withPasteboard { board in
            board.setData(jpegData(), forType: NSPasteboard.PasteboardType("public.jpeg"))
            guard case .image(.data(_, let ext))? = NoteImagePaste.read(from: board)?.first else {
                Issue.record("esperava .data jpg")
                return
            }
            #expect(ext == "jpg")
        }
    }

    @Test("URL de arquivo PNG vira .file")
    func fileURL() throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("foto.png")
        try pngData().write(to: url)
        withPasteboard { board in
            board.writeObjects([url as NSURL])
            guard case .image(.file(let read))? = NoteImagePaste.read(from: board)?.first else {
                Issue.record("esperava .file")
                return
            }
            #expect(read.lastPathComponent == "foto.png")
        }
    }

    @Test("Arquivo de texto com ícone TIFF não é imagem")
    func textFileWithIcon() throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("nota.txt")
        try Data("oi".utf8).write(to: url)
        withPasteboard { board in
            board.writeObjects([url as NSURL])
            board.setData(tiffData(), forType: .tiff)
            #expect(NoteImagePaste.read(from: board) == nil)
        }
    }

    @Test("RTFD com texto, imagem e texto mantém a ordem")
    func rtfdOrder() throws {
        let text = NSMutableAttributedString(string: "antes\n")
        let wrapper = FileWrapper(regularFileWithContents: pngData())
        wrapper.preferredFilename = "figura.png"
        text.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
        text.append(NSAttributedString(string: "\ndepois"))
        let data = try #require(text.rtfd(from: NSRange(location: 0, length: text.length)))
        withPasteboard { board in
            board.setData(data, forType: .rtfd)
            guard let pieces = NoteImagePaste.read(from: board), pieces.count == 3,
                case .text(let first) = pieces[0], case .image(.data(_, let ext)) = pieces[1],
                case .text(let last) = pieces[2]
            else {
                Issue.record("esperava [.text, .image, .text]")
                return
            }
            #expect(first.contains("antes") && !first.contains("\u{FFFC}"))
            #expect(last.contains("depois"))
            #expect(ext == "png")
        }
    }

    @Test("RTF só com texto e TIFF junto é colar texto")
    func rtfWithTIFF() throws {
        let text = NSAttributedString(string: "só texto")
        let data = try #require(text.rtf(from: NSRange(location: 0, length: text.length)))
        withPasteboard { board in
            board.setData(data, forType: .rtf)
            board.setData(text.rtfd(from: NSRange(location: 0, length: text.length)), forType: .rtfd)
            board.setData(tiffData(), forType: .tiff)
            #expect(NoteImagePaste.read(from: board) == nil)
        }
    }

    @Test("Texto com PNG junto vira imagem")
    func textWithPNG() {
        withPasteboard { board in
            board.setString("https://exemplo.com/a.png", forType: .string)
            board.setData(pngData(), forType: .png)
            guard case .image(.data)? = NoteImagePaste.read(from: board)?.first else {
                Issue.record("esperava imagem")
                return
            }
        }
    }

    @Test("Só texto não é imagem")
    func onlyText() {
        withPasteboard { board in
            board.setString("olá", forType: .string)
            #expect(NoteImagePaste.read(from: board) == nil)
        }
    }

    // MARK: Sessão

    private func makeSession(directory: URL) async throws -> (BoardWindowSession, UUID) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas")
        let registry = BoardSessionRegistry(library: library)
        let session = BoardWindowSession(route: route, registry: registry)
        try await makeReady(session)
        let note = try #require(session.model?.createNote())
        return (session, note.id)
    }

    @Test("appendImages acrescenta a linha da imagem ao fim da nota")
    func appendImages() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        model.updateNote(id, title: "T", text: "Começo")
        await session.appendImages([.image(.data(pngData(), fileExtension: "png"))], toNote: id)
        let item = try #require(model.item(id: id))
        let attachment = try #require(item.attachments?.first)
        #expect(item.attachments?.count == 1)
        #expect(item.title == "T")
        #expect(item.text?.hasPrefix("Começo\n\n") == true)
        #expect(item.text?.hasSuffix(NoteImageMarkup.line(fileName: attachment.fileName)) == true)
        #expect(fileExists(attachment.fileName, model: model))
    }

    @Test("A pausa na digitação não grava a nota que deixou de citar a imagem: o arquivo fica para o desfazer do editor")
    func typingPauseKeepsADroppedImage() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        model.updateNote(id, title: "T", text: "Começo")
        await session.appendImages([.image(.data(pngData(), fileExtension: "png"))], toNote: id)
        let withImage = try #require(model.item(id: id))
        let attachment = try #require(withImage.attachments?.first)
        let other = model.createNote()

        // Uma nota sem a linha da imagem e outra com texto novo: a mesma pausa grava só a segunda.
        session.setNoteDraft(NoteDraft(title: "T", text: "Começo, sem a imagem"), for: id)
        session.setNoteDraft(NoteDraft(title: "Outra", text: "Texto novo"), for: other.id)
        await waitUntil("a outra nota ser gravada") { model.item(id: other.id)?.text == "Texto novo" }
        #expect(model.item(id: id) == withImage, "a nota com a imagem tirada espera a conclusão")
        #expect(fileExists(attachment.fileName, model: model))
        await session.handleWindowWillClose()
    }

    @Test("Só a nota aberta na leitura recebe as imagens do ⌘V")
    func noteAcceptingPastedImages() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        #expect(session.noteAcceptingPastedImages == nil)

        session.setNavigation(path: [.item(id)], filter: nil)
        #expect(session.noteAcceptingPastedImages == id)

        session.beginEditing(id)
        #expect(session.noteAcceptingPastedImages == nil)
        session.finishEditing()
        #expect(session.noteAcceptingPastedImages == id)

        let sticky = try #require(session.model?.importText("Não é nota", as: .sticky))
        session.setNavigation(path: [.item(sticky.id)], filter: nil)
        #expect(session.noteAcceptingPastedImages == nil)
    }

    @Test("A imagem colada na edição continua na nota depois de fechar e reabrir o mural")
    func pastedImageSurvivesReopening() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let id = try #require(session.model?.createNote()).id
        let source = directory.appendingPathComponent("foto.png")
        try pngData().write(to: source)

        // O editor põe o marcador no rascunho, grava a imagem (arquivo do Finder) e troca o marcador pela linha final.
        let token = UUID()
        session.setNoteDraft(NoteDraft(title: "Com foto", text: "Texto\n\n\(NoteImageMarkup.pendingLine(token: token))"), for: id)
        let attachment = try #require(await session.prepareNoteImages([.file(source)], for: id).first ?? nil)
        let line = NoteImageMarkup.line(fileName: attachment.fileName)
        session.replacePendingImage(token, with: line, in: id)
        session.commitNoteDrafts()
        await session.handleWindowWillClose()

        let reopened = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: BoardLibrary(rootDirectory: directory)))
        try await makeReady(reopened)
        let model = try #require(reopened.model)
        let item = try #require(model.item(id: id))
        #expect(item.text == "Texto\n\n\(line)")
        #expect(item.attachments?.map(\.fileName) == [attachment.fileName])
        #expect(fileExists(attachment.fileName, model: model), "o arquivo da imagem continua em Items/")
        await reopened.handleWindowWillClose()
    }

    @Test("replacePendingImage troca o marcador no texto gravado")
    func replacePending() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let token = UUID()
        model.updateNote(id, title: "T", text: "a\n\n\(NoteImageMarkup.pendingLine(token: token))\n\nb")
        let line = NoteImageMarkup.line(fileName: "\(UUID().uuidString).png")
        session.replacePendingImage(token, with: line, in: id)
        #expect(model.item(id: id)?.text == "a\n\n\(line)\n\nb")
    }

    @Test("Apresentação invalidada no meio descarta a imagem")
    func invalidatedMidway() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        // A gravação fica presa na trava até a apresentação mudar: a ordem não depende do tempo.
        let gate = Gate()
        session.storeNoteImage = { source, model in
            await gate.pass()
            return await NoteImagePaste.store(source, with: model)
        }
        let task = Task { await session.prepareNoteImages([.data(pngData(), fileExtension: "png")], for: id) }
        await gate.untilSomeoneWaits()
        session.invalidatePresentation()
        gate.open()
        let result = await task.value
        #expect(result.count == 1 && result[0] == nil)
        #expect(model.item(id: id)?.attachments?.isEmpty ?? true)
        let items = directory.appendingPathComponent("Items")
        let leftovers =
            (try? FileManager.default.subpathsOfDirectory(atPath: directory.path))?
            .filter { $0.hasSuffix(".png") } ?? []
        #expect(leftovers.isEmpty, "\(items.path): \(leftovers)")
    }

    @Test("Imagem desfeita voltando ao texto original sai do modelo, do disco e da cópia compartilhada")
    func undoneImageDoesNotLeakIntoExportedCopy() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let model = try #require(session.model)
        let id = model.createNote().id
        model.updateNote(id, title: "Diário", text: "Corpo original")
        await session.flushAndPrepareToLeave()

        // Abre edição, cola imagem e desfaz até voltar exatamente ao título e corpo originais.
        session.beginEditing(id)
        let token = UUID()
        session.setNoteDraft(
            NoteDraft(title: "Diário", text: "Corpo original\n\n\(NoteImageMarkup.pendingLine(token: token))"), for: id)
        let attachment = try #require(await session.prepareNoteImages([.data(pngData(), fileExtension: "png")], for: id).first ?? nil)
        // Enquanto em edição, o arquivo continua protegido para eventual ⇧⌘Z.
        #expect(fileExists(attachment.fileName, model: model))

        session.setNoteDraft(NoteDraft(title: "Diário", text: "Corpo original"), for: id)
        #expect(session.finishEditing())
        let itemAfterFinish = try #require(model.item(id: id))
        #expect(itemAfterFinish.attachments == nil)

        await session.flushAndPrepareToLeave()
        #expect(fileExists(attachment.fileName, model: model) == false)

        // Exporta cópia compartilhável e confirma ausência em board.json e em Items/.
        let exported = try await library.exportPackage(route, profile: .share(includeLocation: false))
        defer { Task { try? await library.cleanupTransfer(exported) } }
        let exportedBoardData = try Data(contentsOf: exported.appendingPathComponent("board.json"))
        let exportedBoard = try JSONDecoder().decode(Board.self, from: exportedBoardData)
        let exportedItem = try #require(exportedBoard.items.first { $0.id == id })
        #expect(exportedItem.attachments == nil)
        let exportedItems =
            (try? FileManager.default.contentsOfDirectory(atPath: exported.appendingPathComponent("Items").path)) ?? []
        #expect(exportedItems.contains(attachment.fileName) == false)

        await session.handleWindowWillClose()
    }

    @Test("Fechar a janela durante a colagem remove o marcador provisório e não deixa arquivo órfão")
    func closingWindowDuringPendingPasteLeavesCleanNoteAndDisk() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let model = try #require(session.model)
        let id = model.createNote().id
        model.updateNote(id, title: "Rascunho", text: "Antes")

        let gate = Gate()
        session.storeNoteImage = { source, model in
            await gate.pass()
            return await NoteImagePaste.store(source, with: model)
        }

        session.beginEditing(id)
        let token = UUID()
        let pendingText = "Antes\n\n\(NoteImageMarkup.pendingLine(token: token))"
        session.setNoteDraft(NoteDraft(title: "Rascunho", text: pendingText), for: id)
        let pasteTask = session.startNoteImagePaste(
            [(token: token, source: .data(pngData(), fileExtension: "png"))],
            for: id,
            replaceInEditor: { _, _ in false }
        )
        await gate.untilSomeoneWaits()

        // Fecha completamente a janela enquanto a gravação ainda está suspensa, depois libera o Gate.
        await session.handleWindowWillClose()
        gate.open()
        await pasteTask?.value

        let reopened = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: BoardLibrary(rootDirectory: directory)))
        try await makeReady(reopened)
        let reopenedModel = try #require(reopened.model)
        let item = try #require(reopenedModel.item(id: id))
        #expect(item.text == "Antes")
        #expect(item.text?.contains("mural-colando:") != true)
        #expect(item.attachments == nil)
        let leftovers =
            (try? FileManager.default.subpathsOfDirectory(atPath: directory.path))?
            .filter { $0.hasSuffix(".png") } ?? []
        #expect(leftovers.isEmpty, "arquivos órfãos: \(leftovers)")
        await reopened.handleWindowWillClose()
    }
}

/// Trava de teste: quem chama `pass()` espera até `open()`; `untilSomeoneWaits()` volta quando alguém está esperando.
@MainActor
private final class Gate {
    private var waiting: CheckedContinuation<Void, Never>?
    private var watcher: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func pass() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiting = continuation
            watcher?.resume()
            watcher = nil
        }
    }

    func untilSomeoneWaits() async {
        guard waiting == nil else { return }
        await withCheckedContinuation { watcher = $0 }
    }

    func open() {
        isOpen = true
        waiting?.resume()
        waiting = nil
    }
}
