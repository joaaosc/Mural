import Foundation
import Testing

@testable import MuralBook

/// Gerador com semente fixa (SplitMix64): a mesma semente dá sempre a mesma sequência, e uma falha se repete.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Zip e EPUB estragados, de todos os jeitos que um arquivo baixado ou copiado de um disco ruim chega: cortado em qualquer ponto,
/// com um byte trocado, com o XML de dentro cortado ou trocado, vazio, lixo e pasta no lugar do arquivo. O que se espera de todos:
/// o leitor recusa com um erro dele (`ZipError` ou `EpubError`) ou abre; nunca cai, nunca fica preso e nunca entrega bytes que não
/// batem com o tamanho e o CRC que o zip declara.
@Suite("Zip e EPUB corrompidos", .timeLimit(.minutes(3)))
struct CorruptedBookFileTests {
    private static let epub3 = EpubFixture.zipData(EpubFixture.epub3Files())
    private static let epub2 = EpubFixture.zipData(EpubFixture.epub2Files())

    private enum Outcome: Equatable {
        case opened
        case refused
    }

    /// Abre o livro como o app faz: zip, pacote, sumário, texto de cada capítulo e a resposta do servidor de esquema. Qualquer erro
    /// que não seja do leitor (`ZipError`, `EpubError`) é defeito.
    private static func open(_ data: Data, _ label: String) -> Outcome {
        do {
            let archive = try ZipArchive(data: data)
            for entry in archive.entries where !entry.isDirectory {
                // O que sai de uma entrada tem o tamanho e o CRC do diretório central, ou não sai.
                let content = try archive.data(for: entry)
                if content.count != entry.size {
                    Issue.record("\(label): \(entry.name) devolveu \(content.count) bytes, o diretório diz \(entry.size)")
                }
            }
            let package = try EpubPackage(archive: archive)
            _ = EpubOutline(package: package, archive: archive)
            let handler = BookSchemeHandler(host: "livro", archive: archive, package: package)
            for item in package.manifest {
                _ = try? EpubText(path: item.path, in: archive)
                if let url = handler.url(for: item.path) { _ = handler.respond(method: "GET", url: url) }
                _ = handler.canServeDocument(at: item.path)
            }
            return .opened
        } catch is ZipError {
            return .refused
        } catch is EpubError {
            return .refused
        } catch {
            Issue.record("\(label): erro de tipo inesperado: \(error)")
            return .refused
        }
    }

    @Test("os livros de partida abrem", arguments: [("EPUB 3", epub3), ("EPUB 2", epub2)])
    func baselineOpens(_ name: String, _ data: Data) {
        #expect(Self.open(data, name) == .opened)
    }

    @Test(
        "cortado em qualquer byte, o zip sempre é recusado (falta o fim do diretório) e nunca cai",
        arguments: [("EPUB 3", epub3), ("EPUB 2", epub2)])
    func truncationAtEveryByte(_ name: String, _ data: Data) {
        for length in 0..<data.count {
            let outcome = Self.open(data.prefix(length), "\(name) cortado em \(length) de \(data.count)")
            if outcome == .opened { Issue.record("\(name) cortado em \(length) de \(data.count): abriu um zip sem o fim do diretório") }
        }
    }

    @Test(
        "com um byte trocado em qualquer lugar, o livro abre ou é recusado e nunca cai", arguments: [("EPUB 3", epub3), ("EPUB 2", epub2)])
    func byteFlipsNeverCrash(_ name: String, _ data: Data) {
        var generator = SeededGenerator(state: UInt64(data.count))
        // Todos os bytes, um de cada vez, com uma máscara sorteada: o zip é pequeno e a varredura inteira leva poucos segundos.
        for position in 0..<data.count {
            var damaged = data
            damaged[position] ^= UInt8.random(in: 1...255, using: &generator)
            _ = Self.open(damaged, "\(name) byte \(position) trocado")
        }
    }

    @Test(
        "lixo colado depois do zip, e o fim do diretório repetido, nunca derrubam o leitor",
        arguments: [("EPUB 3", epub3), ("EPUB 2", epub2)])
    func trailingData(_ name: String, _ data: Data) {
        var generator = SeededGenerator(state: 99)
        for size in [1, 22, 100, 70_000] {
            let junk = Data((0..<size).map { _ in UInt8.random(in: 0...255, using: &generator) })
            _ = Self.open(data + junk, "\(name) com \(size) bytes de lixo no fim")
        }
        _ = Self.open(data + data, "\(name) duas vezes seguidas")
        _ = Self.open(Data(repeating: 0x50, count: 100_000) + data, "\(name) com prefixo PPPP")
    }

    // MARK: XML de dentro do livro

    /// O livro com o conteúdo de `path` trocado por `content` e o CRC refeito: o estrago chega ao leitor de XML, e não só ao zip.
    private static func epub(replacing path: String, with content: Data) -> Data {
        ZipBuilder(
            EpubFixture.epub3Files().map { name, text in
                let bytes = name == path ? content : Data(text.utf8)
                return name == "mimetype" ? ZipBuilder.stored(name, bytes) : ZipBuilder.deflated(name, bytes)
            }
        ).build()
    }

    private static let xmlParts = [
        "META-INF/container.xml", "OEBPS/content.opf", "OEBPS/nav.xhtml", "OEBPS/Text/cap 1.xhtml", "OEBPS/Text/cap2.xhtml",
    ]

    @Test("XML de dentro do livro cortado em qualquer ponto nunca derruba o leitor", arguments: xmlParts)
    func truncatedXML(_ path: String) throws {
        let original = try #require(EpubFixture.epub3Files().first { $0.0 == path }).1
        let bytes = Data(original.utf8)
        for length in stride(from: 0, to: bytes.count, by: 3) {
            _ = Self.open(Self.epub(replacing: path, with: bytes.prefix(length)), "\(path) cortado em \(length) de \(bytes.count)")
        }
    }

    @Test("XML de dentro do livro com um byte trocado nunca derruba o leitor", arguments: xmlParts)
    func flippedXML(_ path: String) throws {
        let original = try #require(EpubFixture.epub3Files().first { $0.0 == path }).1
        let bytes = Data(original.utf8)
        var generator = SeededGenerator(state: UInt64(path.utf8.count))
        for _ in 0..<150 {
            var damaged = bytes
            damaged[Int.random(in: 0..<damaged.count, using: &generator)] ^= UInt8.random(in: 1...255, using: &generator)
            _ = Self.open(Self.epub(replacing: path, with: damaged), "\(path) com byte trocado")
        }
    }

    @Test(
        "XML de dentro do livro vazio, em outra codificação ou com texto que o XML não admite nunca derruba o leitor", arguments: xmlParts)
    func strangeXML(_ path: String) {
        let utf16 = Data("<?xml version=\"1.0\" encoding=\"UTF-16\"?><a/>".utf8)
        let cases: [(String, Data)] = [
            ("vazio", Data()), ("só espaços", Data("   \n".utf8)), ("zeros", Data(count: 2_048)),
            ("UTF-16 declarado em bytes UTF-8", utf16),
            ("caractere de controle", Data("<a>\u{1}\u{2}\u{0}</a>".utf8)),
            ("nulo no meio", Data("<?xml version=\"1.0\"?><a>x\u{0}y</a>".utf8)),
            ("1000 níveis", Data((String(repeating: "<a>", count: 1_000) + String(repeating: "</a>", count: 1_000)).utf8)),
            ("100 mil elementos", Data(("<r>" + String(repeating: "<a/>", count: 100_000) + "</r>").utf8)),
            ("entidades", Data("<!DOCTYPE r [<!ENTITY a \"aaaa\"><!ENTITY b \"&a;&a;&a;&a;\">]><r>&b;&b;</r>".utf8)),
            ("entidade externa", Data("<!DOCTYPE r [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><r>&x;</r>".utf8)),
            ("só a declaração", Data("<?xml version=\"1.0\"?>".utf8)), ("marca solta", Data("<".utf8)),
            ("nome de arquivo", Data("../../x".utf8)),
        ]
        for (name, data) in cases { _ = Self.open(Self.epub(replacing: path, with: data), "\(path) \(name)") }
    }

    // MARK: Arquivos que não são zip

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralF03-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("arquivo de 0 byte, lixo, pasta e arquivo que não existe são recusados com um erro do zip")
    func filesThatAreNotZips() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var generator = SeededGenerator(state: 3)
        let files: [(String, Data)] = [
            ("vazio.epub", Data()), ("um-byte.epub", Data([0x50])), ("assinatura.epub", Data([0x50, 0x4B, 0x03, 0x04])),
            ("zeros.epub", Data(count: 1_048_576)),
            ("lixo.epub", Data((0..<65_536).map { _ in UInt8.random(in: 0...255, using: &generator) })),
            ("texto.epub", Data("isto não é um livro".utf8)), ("png.epub", Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
        ]
        for (name, data) in files {
            let url = folder.appendingPathComponent(name)
            try data.write(to: url)
            #expect(throws: ZipError.self, "\(name)") { _ = try ZipArchive(url: url) }
            #expect(throws: ZipError.self, "\(name)") { _ = try EpubPackage(url: url) }
        }
        // O fim do diretório sozinho é um zip válido e vazio: abre como zip, e como livro é recusado por falta do container.
        let empty = folder.appendingPathComponent("zip-vazio.epub")
        try (Data([0x50, 0x4B, 0x05, 0x06]) + Data(count: 18)).write(to: empty)
        #expect(try ZipArchive(url: empty).entries.isEmpty)
        #expect(throws: EpubError.missingContainer) { _ = try EpubPackage(url: empty) }
        let directory = folder.appendingPathComponent("pasta.epub", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #expect(throws: ZipError.self) { _ = try ZipArchive(url: directory) }
        #expect(throws: ZipError.self) { _ = try ZipArchive(url: folder.appendingPathComponent("nao-existe.epub")) }
    }

    @Test("zip bom que não é um EPUB (sem container.xml, ou com um container que não aponta para nada) é recusado com EpubError")
    func zipsThatAreNotBooks() throws {
        let cases: [(String, [(String, String)])] = [
            ("sem nada", []), ("só o mimetype", [("mimetype", "application/epub+zip")]),
            ("container vazio", [("META-INF/container.xml", "")]),
            ("container sem rootfile", [("META-INF/container.xml", "<container><rootfiles/></container>")]),
            ("rootfile para fora", [("META-INF/container.xml", EpubFixture.container(opf: "../fora.opf"))]),
            ("rootfile ausente", [("META-INF/container.xml", EpubFixture.container(opf: "OEBPS/nao-existe.opf"))]),
        ]
        for (name, files) in cases {
            let archive = try EpubFixture.archive(files)
            #expect(throws: EpubError.self, "\(name)") { _ = try EpubPackage(archive: archive) }
        }
    }

    @Test("a entrada com nome do tipo `../` ou absoluto é recusada na abertura, mesmo no meio de um livro bom")
    func hostileEntryNames() {
        for name in ["../fora.txt", "/etc/passwd", "OEBPS/../../fora.xhtml", "a\\b", "C:\\x"] {
            var builder = ZipBuilder(EpubFixture.epub3Files().map { ZipBuilder.deflated($0.0, $0.1) })
            builder.items.append(ZipBuilder.deflated(name, "x"))
            #expect(throws: ZipError.self, "\(name)") { _ = try ZipArchive(data: builder.build()) }
        }
    }

    @Test("a bomba de compressão em camadas e a que mente no cabeçalho são recusadas sem alocar o que prometem")
    func compressionBombs() throws {
        // 8 MiB de zeros viram poucos KiB: razão acima de 100 em entrada grande.
        let zeros = Data(count: 8 * 1024 * 1024)
        let bomb = ZipBuilder([ZipBuilder.deflated("bomba.bin", zeros)]).build()
        #expect(bomb.count < 100_000)
        #expect(throws: ZipError.suspiciousCompressionRatio("bomba.bin")) { _ = try ZipArchive(data: bomb) }
        // Várias entradas que somam mais que o teto total, cada uma DENTRO dos limites de uma entrada (tamanho no teto e razão de
        // compressão abaixo de 100): só o total as barra. O dado de cada uma é preenchimento do tamanho que o diretório declara (a
        // abertura só lê o diretório), e o teto de 512 MiB é uma fronteira exata: 8 entradas de 64 MiB abrem, a nona estoura.
        func entries(_ count: Int) -> Data {
            let items = (0..<count).map { index -> ZipBuilder.Item in
                var item = ZipBuilder.deflated("parte\(index).bin", Data())
                item.payload = Data(count: 700_000)
                item.size = UInt32(ZipArchive.Limits.maxEntrySize)
                return item
            }
            return ZipBuilder(items).build()
        }
        #expect(ZipArchive.Limits.maxEntrySize * 8 == ZipArchive.Limits.maxTotalSize)
        #expect(try ZipArchive(data: entries(8)).entries.count == 8)
        #expect(throws: ZipError.totalTooLarge) { _ = try ZipArchive(data: entries(9)) }
        // A que mente no cabeçalho: o diretório diz 1000 bytes e o fluxo tem 4 MB. Abre (o diretório está dentro dos tetos), mas a
        // extração para no tamanho declarado + 1 e recusa, sem alocar os 4 MB.
        var liar = ZipBuilder.deflated("mentiroso.bin", Data(count: 4_000_000))
        liar.size = 1_000
        let liarArchive = try ZipArchive(data: ZipBuilder([liar]).build())
        #expect(throws: ZipError.sizeMismatch("mentiroso.bin")) { _ = try liarArchive.data(named: "mentiroso.bin") }
        // Um EPUB inteiro com um capítulo-bomba nunca chega a ser aberto: a bomba é recusada pelo próprio nome.
        let book = ZipBuilder(
            EpubFixture.epub3Files().map { ZipBuilder.deflated($0.0, $0.1) } + [ZipBuilder.deflated("OEBPS/Text/bomba.xhtml", zeros)]
        ).build()
        #expect(throws: ZipError.suspiciousCompressionRatio("OEBPS/Text/bomba.xhtml")) {
            _ = try EpubPackage(archive: ZipArchive(data: book))
        }
    }
}
