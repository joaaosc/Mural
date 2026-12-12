import Foundation
import Testing

@testable import MuralSearch

struct DocumentTextCacheTests {
    private let sample = DocumentText(
        kind: .pdf, segments: [.init(index: 0, label: "1", text: "texto de teste")], isTruncated: false)
    private let stamp = DocumentTextCache.Stamp(size: 100, modified: 5_000)

    private func makeCache() throws -> (DocumentTextCache, URL) {
        let folder = try DocumentFixtures.makeDirectory()
        return (DocumentTextCache(directory: folder.appendingPathComponent("cache", isDirectory: true)), folder)
    }

    @Test func gravaELeDeVoltaComOMesmoCarimbo() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }

        cache.store(sample, fileName: "a.pdf", stamp: stamp)

        #expect(cache.load(fileName: "a.pdf", stamp: stamp) == sample)
    }

    @Test func arquivoMudadoOuOutroNomeNaoAcertaOCache() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        cache.store(sample, fileName: "a.pdf", stamp: stamp)

        #expect(cache.load(fileName: "a.pdf", stamp: .init(size: 101, modified: 5_000)) == nil)
        #expect(cache.load(fileName: "a.pdf", stamp: .init(size: 100, modified: 5_001)) == nil)
        #expect(cache.load(fileName: "b.pdf", stamp: stamp) == nil)
    }

    @Test func cacheCorrompidoVirajaAusenteEPodeSerReescrito() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        cache.store(sample, fileName: "a.pdf", stamp: stamp)
        let file = cache.directory.appendingPathComponent("a.pdf.\(DocumentTextCache.fileExtension)")
        try Data("{ isto não é json".utf8).write(to: file)

        #expect(cache.load(fileName: "a.pdf", stamp: stamp) == nil)
        cache.store(sample, fileName: "a.pdf", stamp: stamp)
        #expect(cache.load(fileName: "a.pdf", stamp: stamp) == sample)
    }

    @Test func versaoAntigaDoFormatoEhIgnorada() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        cache.store(sample, fileName: "a.pdf", stamp: stamp)
        let file = cache.directory.appendingPathComponent("a.pdf.\(DocumentTextCache.fileExtension)")
        let current = try String(contentsOf: file, encoding: .utf8)
        let old = current.replacingOccurrences(of: "\"version\":\(DocumentTextCache.formatVersion)", with: "\"version\":0")
        #expect(old != current)
        try Data(old.utf8).write(to: file)

        #expect(cache.load(fileName: "a.pdf", stamp: stamp) == nil)
    }

    @Test func cacheGravadoAntesDaCorrecaoDeTempoEhIgnoradoEApagadoNaPoda() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        // Como a versão 1 gravava: extensão sem número, texto cortado pelo tempo marcado como completo.
        try FileManager.default.createDirectory(at: cache.directory, withIntermediateDirectories: true)
        let legacy = cache.directory.appendingPathComponent("vivo.pdf.textcache")
        let cut = DocumentText(kind: .pdf, segments: [.init(index: 0, label: "1", text: "só o começo")], isTruncated: false)
        let envelope = #"{"version":1,"fileName":"vivo.pdf","stamp":{"size":100,"modified":5000},"text":"#
        let encoded = try String(decoding: JSONEncoder().encode(cut), as: UTF8.self)
        try Data((envelope + encoded + "}").utf8).write(to: legacy)
        let unrelated = cache.directory.appendingPathComponent("outra-coisa.json")
        try Data("{}".utf8).write(to: unrelated)

        #expect(DocumentTextCache.formatVersion >= 2)
        #expect(cache.load(fileName: "vivo.pdf", stamp: stamp) == nil, "o texto possivelmente cortado não vale como completo")

        // O documento está vivo, mas o arquivo antigo vai embora na poda; o que não é cache não é tocado.
        cache.prune(keeping: ["vivo.pdf"])
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))

        // O cache novo do mesmo documento sobrevive à poda.
        cache.store(sample, fileName: "vivo.pdf", stamp: stamp)
        cache.prune(keeping: ["vivo.pdf"])
        #expect(cache.load(fileName: "vivo.pdf", stamp: stamp) == sample)
    }

    @Test func cacheMaiorQueOTetoNaoELido() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        cache.store(sample, fileName: "a.pdf", stamp: stamp)
        let file = cache.directory.appendingPathComponent("a.pdf.\(DocumentTextCache.fileExtension)")
        try Data(count: DocumentTextCache.maxFileBytes + 1).write(to: file)

        #expect(cache.load(fileName: "a.pdf", stamp: stamp) == nil)
    }

    @Test func nomeComPastaNaoSaiDoDiretorioDoCache() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }

        cache.store(sample, fileName: "../fora.pdf", stamp: stamp)

        #expect(cache.load(fileName: "../fora.pdf", stamp: stamp) == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("fora.pdf.\(DocumentTextCache.fileExtension)").path))
        #expect(!DocumentTextCache.isPlainFileName("a/b.pdf"))
        #expect(!DocumentTextCache.isPlainFileName(".."))
        #expect(!DocumentTextCache.isPlainFileName(""))
        #expect(DocumentTextCache.isPlainFileName("4C1E.pdf"))
    }

    @Test func nomeDeArquivoNoLimiteDoAPFSNaoGeraUmNomeDeCacheGrandeDemais() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        let maximumCacheNameBytes = 255 - DocumentTextCache.fileExtension.utf8.count - 1
        let name = String(repeating: "a", count: maximumCacheNameBytes + 1)

        cache.store(sample, fileName: name, stamp: stamp)

        #expect(cache.load(fileName: name, stamp: stamp) == nil)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: cache.directory.path))?.isEmpty != false)
    }

    @Test func podaApagaSoOCacheDeQuemNaoEstaMaisVivo() throws {
        let (cache, folder) = try makeCache()
        defer { try? FileManager.default.removeItem(at: folder) }
        cache.store(sample, fileName: "vivo.pdf", stamp: stamp)
        cache.store(sample, fileName: "morto.pdf", stamp: stamp)

        cache.prune(keeping: ["vivo.pdf"])

        #expect(cache.load(fileName: "vivo.pdf", stamp: stamp) == sample)
        #expect(cache.load(fileName: "morto.pdf", stamp: stamp) == nil)
    }

    @Test func carimboVemDoTamanhoEDaDataDoArquivo() throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.bin")
        try Data(count: 123).write(to: url)

        let first = try #require(DocumentTextCache.stamp(of: url))
        #expect(first.size == 123)

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: url.path)
        #expect(DocumentTextCache.stamp(of: url)?.modified == 1_000_000)
        #expect(DocumentTextCache.stamp(of: folder.appendingPathComponent("nada")) == nil)
    }
}
