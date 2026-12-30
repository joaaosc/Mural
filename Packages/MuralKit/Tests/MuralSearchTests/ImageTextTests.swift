import Foundation
import ImageIO
import MuralKit
import Testing
import UniformTypeIdentifiers

@testable import MuralSearch

private func imageFile(in folder: URL, name: String = "A.jpg", width: Int = 16) throws -> URL {
    let items = folder.appendingPathComponent("Items", isDirectory: true)
    try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
    let file = items.appendingPathComponent(name)
    let context = try #require(
        CGContext(
            data: nil, width: width, height: 8, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let image = try #require(context.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: 6] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return file
}

struct ImageTextExtractorTests {
    @Test func languagesAndOrientation() async throws {
        let languages = ["pt-BR", "en-US", "es-ES", "fr-FR", "de-DE", "ja-JP"].map { Locale.Language(identifier: $0) }
        let chosen = ImageTextExtractor.selectLanguages(languages, preferred: "fr")
        #expect(chosen.count == 5 && chosen.first?.languageCode == "fr")
        #expect(ImageTextExtractor.selectLanguages([languages[5]], preferred: nil).isEmpty)
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try imageFile(in: folder, width: 3200)
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { image in
            #expect(image.width == 4 && image.height == 1600)
            return ["  São    Paulo ", String(repeating: "👨‍👩‍👦", count: 1_000)]
        }
        let source = try await extractor.prepare(fileURL: file, fileName: "A.jpg")
        let text = try await extractor.recognize(source)
        #expect(text.textBytes <= 16_384 && text.isTruncated)
        let line = try #require(text.segments.first?.text)
        #expect(line.hasPrefix("São Paulo ") && line.hasSuffix("👨‍👩‍👦"))
        let empty = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in ["   "] }
        #expect(try await empty.recognize(source).segments.isEmpty)
    }

    @Test func localRegularFilesOnly() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try imageFile(in: folder)
        let link = file.deletingLastPathComponent().appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(ImageTextExtractor.stamp(fileURL: link, fileName: "link") == nil)
        #expect(ImageTextExtractor.stamp(fileURL: file, fileName: "../A.jpg") == nil)
        #expect(ImageTextExtractor.stamp(fileURL: folder.appendingPathComponent("A.jpg"), fileName: "A.jpg") == nil)
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in
            Issue.record("Arquivo inválido chegou ao OCR")
            return []
        }
        try Data([1, 2, 3]).write(to: file)
        let source = try await extractor.prepare(fileURL: file, fileName: "A.jpg")
        await #expect(throws: ImageTextExtractor.ExtractionError.self) { try await extractor.recognize(source) }
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(ImageTextExtractor.maxFileBytes + 1))
        try handle.close()
        #expect(!source.isCurrent())
        await #expect(throws: ImageTextExtractor.ExtractionError.self) { try await extractor.prepare(fileURL: file, fileName: "A.jpg") }
        #expect(throws: DocumentTextExtractor.ExtractionError.self) { try DocumentTextExtractor.extract(from: file, kind: .image) }
    }
}

struct ImageTextCacheTests {
    @Test func identityAndEviction() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = try imageFile(in: folder)
        let b = a.deletingLastPathComponent().appendingPathComponent("B.jpg")
        try FileManager.default.copyItem(at: a, to: b)
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in [] }
        let key = try await extractor.prepare(fileURL: a, fileName: "A.jpg").key
        #expect(try await extractor.prepare(fileURL: b, fileName: "B.jpg").key == key)
        var bytes = try Data(contentsOf: b)
        bytes[0] ^= 1
        try bytes.write(to: b)
        let other = try await extractor.prepare(fileURL: b, fileName: "B.jpg").key
        #expect(key != other)
        let text = DocumentText(kind: .image)
        let cache = ImageTextCache(directory: folder, limit: 250)
        await cache.store(text, for: key)
        #expect(await cache.load(key) == text)
        await cache.store(text, for: other)
        #expect(await cache.load(key) == nil)
        #expect(await cache.load(other) == text)
        let file = folder.appendingPathComponent("v1/\(other.value).ocr")
        var old = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        old["version"] = 0
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        #expect(await cache.load(other) == nil)
        try Data("corrompido".utf8).write(to: file)
        #expect(await cache.load(other) == nil)
        await cache.prune(keeping: [])
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let unwritable = ImageTextCache(directory: a)
        await unwritable.store(text, for: key)
        #expect(await unwritable.load(key) == nil)
    }
}

private actor RecognitionProbe {
    var calls = 0
    var maximum = 0
    var running = 0
    var delays: [Duration] = []
    var hold = false

    func recognize() async throws -> [String] {
        calls += 1
        running += 1
        maximum = max(maximum, running)
        defer { running -= 1 }
        while hold { try await Task.sleep(for: .milliseconds(5)) }
        return ["Crédito de verão"]
    }

    func count() { calls += 1 }
    func delay(_ duration: Duration) { delays.append(duration) }
    func pause() { hold = true }
    func resume() { hold = false }
}

extension DocumentTextIndexerTests {
    @Test(arguments: [false, true])
    func retryAfterImageRemoval(fileMissing: Bool) async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = BoardID()
        let first = BoardItem(kind: .image, title: "A", fileName: "A.jpg")
        let second = BoardItem(kind: .image, title: "B", fileName: "B.jpg")
        let jobs = try [first, second].enumerated().map { offset, item in
            let name = try #require(item.fileName)
            let file = try imageFile(in: folder, name: name, width: 16 + offset)
            return DocumentTextIndexer.Job(id: .item(id, item.id), fileURL: file, fileName: name, kind: .image)
        }
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in ["orçamento"] }
        let source = try await extractor.prepare(fileURL: jobs[0].fileURL, fileName: jobs[0].fileName)
        let text = try await IndexedDocumentText(extractor.recognize(source), source: source.key.value)
        let index = SearchIndex(imageByteLimit: text.byteCount)
        let refreshes = RecognitionProbe()
        let indexer = DocumentTextIndexer(
            index: index, cache: nil, imageCache: ImageTextCache(directory: folder),
            extractor: extractor, sleep: { _ in }, didIndex: { await refreshes.count() })
        let query = SearchQuery(parsing: "orçamento")
        await index.replace(boardID: id, board: Board(items: [first, second]), name: "Teste", updatedAt: .now)
        await indexer.updateImages(jobs, complete: true)
        await indexer.waitUntilIdle()
        #expect(await index.search(query).groups.flatMap(\.hits).map(\.document.id) == [jobs[0].id])
        #expect(await index.documentTextSource(for: jobs[1].id) != nil)
        #expect(await refreshes.calls == 1, "A imagem que não coube na memória não refaz a busca à toa")
        if fileMissing {
            try FileManager.default.removeItem(at: jobs[0].fileURL)
        } else {
            await index.replace(boardID: id, board: Board(items: [second]), name: "Teste", updatedAt: .now)
        }
        await indexer.updateImages(fileMissing ? [jobs[1], jobs[0]] : [jobs[1]], complete: true)
        await indexer.waitUntilIdle()
        #expect(await index.search(query).groups.flatMap(\.hits).map(\.document.id) == [jobs[1].id])
    }

    /// O texto de uma imagem apagada sai do disco mesmo que outra do mural falte, não abra ou seja grande demais.
    @Test(arguments: ["corrompida", "ausente", "enorme", "vazia"])
    func unreadableImageDoesNotHoldCleanup(kind: String) async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try ["A.jpg", "B.jpg", "C.jpg"].enumerated().map { try imageFile(in: folder, name: $1, width: 16 + $0) }
        switch kind {
        case "corrompida": try Data([1, 2, 3, 4]).write(to: files[2])
        case "ausente": try FileManager.default.removeItem(at: files[2])
        default:
            let handle = try FileHandle(forWritingTo: files[2])
            try handle.truncate(atOffset: kind == "vazia" ? 0 : UInt64(ImageTextExtractor.maxFileBytes + 1))
            try handle.close()
        }
        let id = BoardID()
        let items = files.map { BoardItem(kind: .image, title: "Foto", fileName: $0.lastPathComponent) }
        let jobs = zip(items, files).map { item, file in
            DocumentTextIndexer.Job(id: .item(id, item.id), fileURL: file, fileName: file.lastPathComponent, kind: .image)
        }
        /// Quantos textos sobram no disco depois de uma passada completa com estes cartões, num app recém-aberto.
        func saved(_ kept: [Int], languages: [String] = ["pt-BR"]) async throws -> Int {
            let index = SearchIndex()
            let indexer = DocumentTextIndexer(
                index: index, cache: nil, imageCache: ImageTextCache(directory: folder),
                extractor: ImageTextExtractor(supportedLanguages: languages) { _ in ["Crédito de verão"] }, sleep: { _ in })
            await index.replace(boardID: id, board: Board(items: kept.map { items[$0] }), name: "Teste", updatedAt: .now)
            await indexer.updateImages(kept.map { jobs[$0] }, complete: true)
            await indexer.waitUntilIdle()
            return try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("v1").path).count
        }
        #expect(try await saved([0, 1, 2]) == 2)
        #expect(try await saved([0, 2], languages: []) == 2, "Sem conseguir ler nada, nada é apagado")
        #expect(try await saved([0, 2]) == 1)
    }

    @Test func serialThrottledImagesAndWarmCache() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = BoardID()
        let index = SearchIndex()
        let cache = ImageTextCache(directory: folder)
        let probe = RecognitionProbe()
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in try await probe.recognize() }
        let indexer = DocumentTextIndexer(
            index: index, cache: nil, imageCache: cache, extractor: extractor,
            sleep: { await probe.delay($0) })
        var jobs: [DocumentTextIndexer.Job] = []
        var items: [BoardItem] = []
        for number in 1...11 {
            let file = try imageFile(in: folder, name: "\(number).jpg", width: number + 8)
            let item = BoardItem(kind: .image, title: "Foto", fileName: file.lastPathComponent)
            items.append(item)
            jobs.append(.init(id: .item(id, item.id), fileURL: file, fileName: file.lastPathComponent, kind: .image))
        }
        let copy = BoardItem(kind: .image, title: "Cópia", fileName: jobs[0].fileName)
        items.append(copy)
        jobs.append(.init(id: .item(id, copy.id), fileURL: jobs[0].fileURL, fileName: jobs[0].fileName, kind: .image))
        await index.replace(boardID: id, board: Board(items: items), name: "Teste", updatedAt: .now)
        await indexer.setImagesPaused(true)
        await indexer.updateImages(jobs + jobs, complete: true)
        #expect(await probe.calls == 0)
        await indexer.setImagesPaused(false)
        await indexer.waitUntilIdle()
        #expect(await probe.calls == 11)
        #expect(await probe.maximum == 1)
        #expect(await probe.delays == Array(repeating: Duration.milliseconds(300), count: 9) + [.milliseconds(2300)])
        #expect(await index.search(SearchQuery(parsing: "credito")).groups.flatMap(\.hits).count == 12)
        await indexer.updateImages(jobs, complete: true)
        await indexer.waitUntilIdle()
        #expect(await probe.calls == 11)
        await indexer.updateImages([], complete: true)
        await indexer.waitUntilIdle()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("v1").path).isEmpty)
    }

    @Test func cancelDuringVisionAndPrioritizeDocuments() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try imageFile(in: folder)
        let id = BoardID()
        let photo = BoardItem(kind: .image, title: "Foto", fileName: "A.jpg")
        let pdf = BoardItem(kind: .pdf, title: "Manual", fileName: "B.pdf")
        let manual = folder.appendingPathComponent("B.pdf")
        DocumentFixtures.writePDF(["garantia"], to: manual)
        let index = SearchIndex()
        await index.replace(boardID: id, board: Board(items: [photo, pdf]), name: "Teste", updatedAt: .now)
        let probe = RecognitionProbe()
        await probe.pause()
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in try await probe.recognize() }
        let indexer = DocumentTextIndexer(index: index, cache: nil, imageCache: ImageTextCache(directory: folder), extractor: extractor)
        let job = DocumentTextIndexer.Job(id: .item(id, photo.id), fileURL: file, fileName: "A.jpg", kind: .image)
        await indexer.enqueue([job, .init(id: .item(id, pdf.id), fileURL: manual, fileName: "B.pdf", kind: .pdf)])
        for _ in 0..<200 where await probe.calls == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await probe.calls == 1)
        #expect(await index.documentTextSource(for: .item(id, pdf.id)) != nil)
        await indexer.cancel()
        await indexer.waitUntilIdle()
        #expect(await index.documentTextSource(for: job.id) == nil)
        await probe.resume()
        await indexer.enqueue([job])
        await indexer.waitUntilIdle()
        #expect(await probe.calls == 2)
        #expect(await index.documentTextSource(for: job.id) != nil)
    }

    @Test func memoryLimitStopsVisionAndIgnoresPDFRemovalForImageLimit() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = BoardID()
        let first = BoardItem(kind: .image, title: "A", fileName: "A.jpg")
        let second = BoardItem(kind: .image, title: "B", fileName: "B.jpg")
        let third = BoardItem(kind: .image, title: "C", fileName: "C.jpg")
        let pdfItem = BoardItem(kind: .pdf, title: "Manual", fileName: "M.pdf")
        let jobs = try [first, second, third].enumerated().map { offset, item in
            let name = try #require(item.fileName)
            let file = try imageFile(in: folder, name: name, width: 16 + offset)
            return DocumentTextIndexer.Job(id: .item(id, item.id), fileURL: file, fileName: name, kind: .image)
        }
        let probe = RecognitionProbe()
        let refreshes = RecognitionProbe()
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in try await probe.recognize() }
        let sampleSource = try await extractor.prepare(fileURL: jobs[0].fileURL, fileName: jobs[0].fileName)
        let sampleText = IndexedDocumentText(
            DocumentText(kind: .image, segments: [.init(index: 0, label: "", text: "Crédito de verão")]),
            source: sampleSource.key.value)
        let index = SearchIndex(documentByteLimit: sampleText.byteCount * 4, imageByteLimit: sampleText.byteCount)
        let indexer = DocumentTextIndexer(
            index: index, cache: nil, imageCache: ImageTextCache(directory: folder),
            extractor: extractor, sleep: { _ in }, didIndex: { await refreshes.count() })

        await index.replace(boardID: id, board: Board(items: [first, second, third, pdfItem]), name: "Teste", updatedAt: .now)
        let pdfText = IndexedDocumentText(
            DocumentText(kind: .pdf, segments: [.init(index: 0, label: "1", text: "manual tecnico")]), source: "M")
        #expect(await index.setDocumentText(pdfText, for: .item(id, pdfItem.id)))
        await indexer.updateImages(jobs, complete: true)
        await indexer.waitUntilIdle()

        // Só a primeira imagem usa o Vision e dispara didIndex; as demais são recusadas antes do OCR pelo teto cheio.
        #expect(await probe.calls == 1)
        #expect(await refreshes.calls == 1)
        #expect(await index.documentTextSource(for: jobs[1].id) != nil)
        #expect(await index.documentTextSource(for: jobs[2].id) != nil)

        // Remover um PDF não libera o teto próprio de imagens (imageByteLimit): as imagens recusadas continuam quietas.
        await index.replace(boardID: id, board: Board(items: [first, second, third]), name: "Teste", updatedAt: .now)
        await indexer.updateImages(jobs, complete: true)
        await indexer.waitUntilIdle()
        #expect(await probe.calls == 1)
        #expect(await refreshes.calls == 1)

        // Remover a primeira imagem libera imageByteLimit e a segunda passa a ser indexada.
        await index.replace(boardID: id, board: Board(items: [second, third]), name: "Teste", updatedAt: .now)
        await indexer.updateImages([jobs[1], jobs[2]], complete: true)
        await indexer.waitUntilIdle()
        #expect(await probe.calls == 2)
        #expect(await refreshes.calls == 2)
        #expect(await index.search(SearchQuery(parsing: "credito")).groups.flatMap(\.hits).map(\.document.id) == [jobs[1].id])
    }
}

extension SearchDocumentTextTests {
    @Test func imageSearchAndStalePublication() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try imageFile(in: folder)
        let id = BoardID()
        var photo = BoardItem(kind: .image, title: "Foto", fileName: "A.jpg")
        let titled = BoardItem(kind: .image, title: "Crédito", fileName: "B.jpg")
        let job = DocumentTextIndexer.Job(id: .item(id, photo.id), fileURL: file, fileName: "A.jpg", kind: .image)
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in ["Crédito de verão"] }
        let source = try await extractor.prepare(fileURL: file, fileName: job.fileName)
        let text = try await IndexedDocumentText(extractor.recognize(source), source: source.key.value)
        let request = SearchIndex.ImageRequest(job: job, stamp: source.stamp)
        let index = SearchIndex()
        await index.replace(boardID: id, board: Board(items: [photo, titled]), name: "Teste", updatedAt: .now)
        _ = await index.registerImages([request])
        #expect(await index.publishImage(text, source: source, request: request))
        let results = await index.search(SearchQuery(parsing: "credito")).groups.flatMap(\.hits)
        #expect(results.map(\.document.title) == ["Crédito", "Foto"])
        let hit = try #require(results.last)
        #expect(hit.field == .imageText && hit.location == nil && hit.score == 5)
        #expect(hit.snippet?.matches.count == 1 && hit.document.fields[.imageText] == nil)
        for query in ["tipo:imagem \"credito de verao\"", "zzz OU verao"] {
            #expect(await index.search(SearchQuery(parsing: query)).groups.flatMap(\.hits).map(\.document.id) == [job.id])
        }
        for query in ["texto:verao", "legenda:verao", "foto -verao"] {
            #expect(await index.search(SearchQuery(parsing: query)).groups.isEmpty)
        }
        photo.fileName = "C.jpg"
        await index.replace(boardID: id, board: Board(items: [photo]), name: "Teste", updatedAt: .now)
        #expect(await index.search(SearchQuery(parsing: "verao")).groups.isEmpty)
        photo.fileName = "A.jpg"
        await index.replace(boardID: id, board: Board(items: [photo]), name: "Teste", updatedAt: .now)
        _ = await index.registerImages([.init(job: job, stamp: source.stamp)])
        #expect(await index.publishImage(text, source: source, request: request) == false)
        let small = SearchIndex(imageByteLimit: 5)
        await small.replace(boardID: id, board: Board(items: [photo]), name: "Teste", updatedAt: .now)
        _ = await small.registerImages([request])
        #expect(await small.publishImage(text, source: source, request: request) == false)
        #expect(await small.search(SearchQuery(parsing: "verao")).groups.isEmpty)

        let shared = SearchIndex(documentByteLimit: text.byteCount)
        let book = BoardItem(kind: .pdf, title: "PDF", fileName: "C.pdf")
        await shared.replace(boardID: id, board: Board(items: [photo, book]), name: "Teste", updatedAt: .now)
        _ = await shared.registerImages([request])
        #expect(await shared.publishImage(text, source: source, request: request))
        #expect(await shared.documentTextSource(for: job.id) != nil)
        let pdf = IndexedDocumentText(DocumentText(kind: .pdf, segments: [.init(index: 0, label: "1", text: "livro")]), source: "C")
        #expect(await shared.setDocumentText(pdf, for: .item(id, book.id)))
        // O texto da imagem sai da busca, mas a fonte despejada fica lembrada para não entrar em laço enquanto o PDF ocupar o teto.
        #expect(await shared.search(SearchQuery(parsing: "verao")).groups.isEmpty)
        #expect(await shared.documentTextSource(for: job.id) == source.key.value)
        #expect(await shared.registerImages([request]).isEmpty)
        #expect(await shared.search(SearchQuery(parsing: "livro")).groups.count == 1)
        // Quando o PDF sai do mural, a imagem despejada volta a ficar elegível.
        await shared.replace(boardID: id, board: Board(items: [photo]), name: "Teste", updatedAt: .now)
        #expect(await shared.documentTextSource(for: job.id) == nil)
        #expect(await shared.registerImages([request]).count == 1)
        try Data("modificada".utf8).write(to: file, options: .atomic)
        #expect(await shared.publishImage(text, source: source, request: request) == false)
    }
}
