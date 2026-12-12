import Foundation
import Testing

@testable import MuralBook

struct ZipArchiveTests {
    private let mebibyte = 1024 * 1024

    private func archive(_ items: ZipBuilder.Item...) throws -> ZipArchive {
        try ZipArchive(data: ZipBuilder(items).build())
    }

    // MARK: Leitura correta

    @Test func crcConfereComOValorConhecido() {
        // Vetor de teste padrão do CRC-32: sem ele, o gerador e o leitor poderiam errar do mesmo jeito e concordar.
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.checksum(Data()) == 0)
    }

    @Test func zipFeitoPorOutraFerramentaEhLido() throws {
        // Zip real (Info-ZIP): um arquivo com deflate e outro guardado. Prova que o deflate do Compression lê o que
        // o mundo grava, não só o que o próprio teste comprimiu.
        let base64 =
            "UEsDBBQAAAAIAG8Ual03gzPMIAAAAGgAAAAFAAAAYS50eHTLz0lUyC3NS8nXUchJzSzJL1JISVWoyizQU8inpgwXAFBLAwQKAAAAAABvFGpdPvUrYAgAAAAIAAAABQAAAGIudHh0Z3VhcmRhZG9QSwECHgMUAAAACABvFGpdN4MzzCAAAABoAAAABQAAAAAAAAABAAAApIEAAAAAYS50eHRQSwECHgMKAAAAAABvFGpdPvUrYAgAAAAIAAAABQAAAAAAAAAAAAAApIFDAAAAYi50eHRQSwUGAAAAAAIAAgBmAAAAbgAAAAAA"
        let zip = try ZipArchive(data: try #require(Data(base64Encoded: base64)))
        #expect(zip.entries.map(\.name) == ["a.txt", "b.txt"])
        #expect(zip.entries.map(\.method) == [.deflate, .stored])
        let expected = String(repeating: "ola mundo, leitor de zip. ", count: 3) + "ola mundo, leitor de zip.\n"
        #expect(try zip.data(named: "a.txt") == Data(expected.utf8))
        #expect(try zip.data(named: "b.txt") == Data("guardado".utf8))
        #expect(zip.entry(named: "a.txt")?.crc32 == 0xCC33_8337)
    }

    @Test func guardadoEDeflateSaoLidosCerto() throws {
        let text = Data(String(repeating: "texto repetido ", count: 200).utf8)
        let binary = Data((0..<2000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
        let zip = try archive(
            ZipBuilder.stored("mimetype", "application/epub+zip"),
            ZipBuilder.deflated("OEBPS/texto.txt", text),
            ZipBuilder.deflated("bin/dados.bin", binary),
            ZipBuilder.stored("vazio.txt"),
            ZipBuilder.deflated("vazio-deflate.txt", Data()),
            ZipBuilder.stored("pasta/"))
        #expect(zip.entries.count == 6)
        #expect(try zip.data(named: "mimetype") == Data("application/epub+zip".utf8))
        #expect(try zip.data(named: "OEBPS/texto.txt") == text)
        #expect(try zip.data(named: "bin/dados.bin") == binary)
        #expect(try zip.data(named: "vazio.txt").isEmpty)
        #expect(try zip.data(named: "vazio-deflate.txt").isEmpty)
        let texto = try #require(zip.entry(named: "OEBPS/texto.txt"))
        #expect(texto.method == .deflate)
        #expect(texto.size == text.count)
        #expect(texto.compressedSize < text.count)
        #expect(zip.entry(named: "pasta/")?.isDirectory == true)
        #expect(zip.entry(named: "mimetype")?.isDirectory == false)
    }

    @Test func razaoCumulativaNaoDependeDaOrdemDasEntradas() throws {
        let compressed = Data(count: 600 * 1024)
        let incompressible = Data((0..<(1200 * 1024)).map { UInt8(truncatingIfNeeded: $0 &* 73 &+ $0 / 7) })
        let first = ZipBuilder.deflated("a.txt", compressed)
        let second = ZipBuilder.deflated("b.txt", incompressible)

        #expect(try ZipArchive(data: ZipBuilder([first, second]).build()).entries.count == 2)
        #expect(try ZipArchive(data: ZipBuilder([second, first]).build()).entries.count == 2)

        #expect(throws: ZipError.self) {
            try ZipArchive(data: ZipBuilder([first, ZipBuilder.deflated("b.txt", compressed)]).build())
        }
    }

    @Test func comentarioNoFimDoArquivoNaoAtrapalha() throws {
        let data = ZipBuilder([ZipBuilder.stored("a.txt", "a")]).build(comment: Data(String(repeating: "c", count: 300).utf8))
        #expect(try ZipArchive(data: data).data(named: "a.txt") == Data("a".utf8))
    }

    @Test func zipSemEntradasAbreVazio() throws {
        #expect(try ZipArchive(data: ZipBuilder().build()).entries.isEmpty)
    }

    @Test func nomeRepetidoVaiParaAPrimeiraEntrada() throws {
        let zip = try archive(ZipBuilder.stored("x", "primeiro"), ZipBuilder.stored("x", "segundo"))
        #expect(try zip.data(named: "x") == Data("primeiro".utf8))
    }

    @Test func nomesQueSoDiferemNaNormalizacaoUnicodeSaoOMesmoNome() throws {
        // "é" composto (NFC) e "e" + acento combinante (NFD) são o mesmo `String` no Swift: vale a primeira entrada, a
        // segunda continua em `entries` mas não é alcançável por nome. É o comportamento desejado (documentado no índice).
        let composed = "\u{00E9}.xhtml"
        let decomposed = "e\u{0301}.xhtml"
        let zip = try archive(ZipBuilder.stored(composed, "primeiro"), ZipBuilder.stored(decomposed, "segundo"))
        #expect(zip.entries.count == 2)
        #expect(try zip.data(named: composed) == Data("primeiro".utf8))
        #expect(try zip.data(named: decomposed) == Data("primeiro".utf8))
        #expect(zip.entry(named: decomposed)?.name == composed)
    }

    @Test func entradaAusenteLancaEntryNotFound() throws {
        let zip = try archive(ZipBuilder.stored("a", "a"))
        #expect(throws: ZipError.entryNotFound("b")) { try zip.data(named: "b") }
    }

    @Test func leituraPorURLUsaOArquivoMapeado() throws {
        try withTemporaryDirectory { directory in
            let file = directory.appendingPathComponent("livro.zip")
            try ZipBuilder([ZipBuilder.deflated("a.txt", "conteúdo")]).build().write(to: file)
            let zip = try ZipArchive(url: file)
            #expect(try zip.data(named: "a.txt") == Data("conteúdo".utf8))
            #expect(throws: ZipError.unreadable("ausente.zip")) {
                try ZipArchive(url: directory.appendingPathComponent("ausente.zip"))
            }
        }
    }

    // MARK: Arquivos que não são zip

    @Test func arquivoVazioENaoZipSaoRecusados() throws {
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data()) }
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data("PK".utf8)) }
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: Data(String(repeating: "isto não é um zip. ", count: 40).utf8)) }
        // Um zip cortado no meio perde o registro de fim.
        let whole = ZipBuilder([ZipBuilder.stored("a.txt", "abcdef")]).build()
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: whole.prefix(whole.count / 2)) }
        try withTemporaryDirectory { directory in
            let empty = directory.appendingPathComponent("vazio.zip")
            try Data().write(to: empty)
            #expect(throws: ZipError.self) { try ZipArchive(url: empty) }
        }
    }

    @Test func fatiaDeDataTambemEhLida() throws {
        // Um `Data` fatiado não começa no índice 0: o leitor copia antes de somar deslocamentos.
        let whole = ZipBuilder([ZipBuilder.stored("a.txt", "fatia")]).build()
        let padded = Data(repeating: 0, count: 10) + whole
        let zip = try ZipArchive(data: padded[10...])
        #expect(try zip.data(named: "a.txt") == Data("fatia".utf8))
    }

    // MARK: CRC e tamanho

    @Test func crcErradoEhRecusadoNaExtracao() throws {
        var stored = ZipBuilder.stored("a.txt", "conteúdo")
        stored.crc = 0xDEAD_BEEF
        var deflated = ZipBuilder.deflated("b.txt", String(repeating: "x", count: 500))
        deflated.crc = 1
        let zip = try archive(stored, deflated, ZipBuilder.stored("c.txt", "ok"))
        #expect(throws: ZipError.crcMismatch("a.txt")) { try zip.data(named: "a.txt") }
        #expect(throws: ZipError.crcMismatch("b.txt")) { try zip.data(named: "b.txt") }
        #expect(try zip.data(named: "c.txt") == Data("ok".utf8))
    }

    @Test func cabecalhoQueDeclaraMenosQueOFluxoTemEhRecusado() throws {
        // Declara 1 KiB, mas o fluxo deflate tem 10 KiB: o leitor para em 1 KiB + 1 byte e recusa.
        var item = ZipBuilder.deflated("a.txt", Data(repeating: 0x61, count: 10 * 1024))
        item.size = 1024
        let zip = try archive(item)
        #expect(throws: ZipError.sizeMismatch("a.txt")) { try zip.data(named: "a.txt") }
    }

    @Test func bombaQueMenteNoCabecalhoNaoAlocaOQueTem() throws {
        // 8 MiB de zeros comprimem para alguns KiB; o cabeçalho diz 1 KiB. Só 1 KiB + 1 byte é alocado e o resultado é erro.
        var item = ZipBuilder.deflated("bomba.bin", Data(count: 8 * mebibyte))
        item.size = 1024
        let zip = try archive(item)
        #expect(throws: ZipError.sizeMismatch("bomba.bin")) { try zip.data(named: "bomba.bin") }
    }

    @Test func cabecalhoQueDeclaraMaisQueOFluxoTemEhRecusado() throws {
        var item = ZipBuilder.deflated("a.txt", Data(repeating: 0x61, count: 1000))
        item.size = 2000
        let zip = try archive(item)
        #expect(throws: ZipError.sizeMismatch("a.txt")) { try zip.data(named: "a.txt") }
    }

    @Test func fluxoDeflateCorrompidoEhRecusado() throws {
        var item = ZipBuilder.deflated("a.txt", Data(repeating: 0x61, count: 1000))
        item.payload = Data(repeating: 0xFF, count: item.payload.count)
        let zip = try archive(item)
        #expect(throws: ZipError.corruptEntry("a.txt")) { try zip.data(named: "a.txt") }
    }

    @Test func guardadoComTamanhosDiferentesEhRecusadoNaAbertura() {
        var item = ZipBuilder.stored("a.txt", "abcdef")
        item.size = 3
        #expect(throws: ZipError.sizeMismatch("a.txt")) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func cabecalhoLocalInvalidoEhRecusadoNaExtracao() throws {
        var data = ZipBuilder([ZipBuilder.stored("a.txt", "abc")]).build()
        data.patchLE32(at: 0, 0)  // estraga a assinatura do cabeçalho local
        let zip = try ZipArchive(data: data)
        #expect(throws: ZipError.entryOutOfBounds("a.txt")) { try zip.data(named: "a.txt") }
    }

    @Test func dadosDaEntradaForaDoArquivoSaoRecusadosNaAbertura() {
        var data = ZipBuilder([ZipBuilder.stored("a.txt", "abc")]).build()
        let directoryStart = Int(data.readLE32(at: data.count - 6))
        data.patchLE32(at: directoryStart + 42, 0x00FF_FFFF)  // deslocamento do cabeçalho local
        #expect(throws: ZipError.entryOutOfBounds("a.txt")) { try ZipArchive(data: data) }
    }

    @Test func cabecalhosLocaisSobrepostosSaoRecusadosNaAbertura() {
        let first = ZipBuilder.stored("a.txt", "primeira")
        let second = ZipBuilder.stored("b.txt", "segunda")
        var data = ZipBuilder([first, second]).build()
        let directoryStart = Int(data.readLE32(at: data.count - 6))
        let secondCentralEntry = directoryStart + 46 + first.name.utf8.count
        data.patchLE32(at: secondCentralEntry + 42, 0)

        #expect(throws: ZipError.corruptEntry("local entries overlap")) { try ZipArchive(data: data) }
    }

    // MARK: Nomes

    @Test(arguments: ["../x", "/abs", "a/../b", "a/..", "..", "a\\b", "C:\\x", "a\u{01}b", "a\u{7F}b", "a\0b"])
    func nomeInseguroEhRecusado(_ name: String) {
        #expect(throws: ZipError.unsafeName(name)) { try ZipArchive(data: ZipBuilder([ZipBuilder.stored(name, "x")]).build()) }
    }

    @Test func nomeVazioEhRecusado() {
        #expect(throws: ZipError.unsafeName("")) { try ZipArchive(data: ZipBuilder([ZipBuilder.stored("", "x")]).build()) }
    }

    @Test func nomeQueNaoEhUTF8EhRecusado() {
        var item = ZipBuilder.stored("placeholder", "x")
        item.rawName = Data([0x61, 0xFF, 0xFE, 0x62])
        #expect(throws: ZipError.self) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func pontosQueNaoSaoUmComponenteDeSubidaSaoAceitos() throws {
        let zip = try archive(ZipBuilder.stored("a..b/c.txt", "x"), ZipBuilder.stored("..oculto", "y"), ZipBuilder.stored("dir/...", "z"))
        #expect(zip.entries.count == 3)
    }

    // MARK: Tetos

    @Test func dezMilEntradasAbremEDezMilEUmaEhRecusada() throws {
        func zip(count: Int) -> Data { ZipBuilder((0..<count).map { ZipBuilder.stored("f\($0)") }).build() }
        #expect(try ZipArchive(data: zip(count: 10_000)).entries.count == 10_000)
        #expect(throws: ZipError.tooManyEntries) { try ZipArchive(data: zip(count: 10_001)) }
    }

    @Test func entradaMaiorQueOTetoEhRecusada() {
        var item = ZipBuilder.deflated("grande.bin", Data(repeating: 1, count: 100))
        item.size = UInt32(64 * mebibyte + 1)
        item.compressedSize = UInt32(64 * mebibyte)  // evita que a razão seja a recusa que dispara
        item.payload = Data()
        #expect(throws: ZipError.entryTooLarge("grande.bin")) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func somaAcimaDoTetoEhRecusada() throws {
        // Cada entrada declara 64 MiB (o máximo) com um fluxo de ~700 KB, razão de ~96×: passa por entrada, não pela soma.
        func entry(_ index: Int) -> ZipBuilder.Item {
            var item = ZipBuilder.deflated("e\(index)", Data())
            item.payload = Data(count: 700_000)
            item.size = UInt32(64 * mebibyte)
            return item
        }
        // Oito entradas somam exatamente 512 MiB, o teto.
        #expect(try ZipArchive(data: ZipBuilder((0..<8).map(entry)).build()).entries.count == 8)
        #expect(throws: ZipError.totalTooLarge) { try ZipArchive(data: ZipBuilder((0..<9).map(entry)).build()) }
    }

    @Test func razaoAcimaDeCemEhRecusadaEmEntradaGrande() throws {
        var item = ZipBuilder.deflated("bomba.bin", Data())
        item.payload = Data(count: 10_000)
        item.size = UInt32(mebibyte + 1)  // 104× e acima de 1 MiB
        #expect(throws: ZipError.suspiciousCompressionRatio("bomba.bin")) { try ZipArchive(data: ZipBuilder([item]).build()) }

        // Bomba de verdade: 2 MiB de zeros comprimem para ~2 KB.
        let real = ZipBuilder.deflated("zeros.bin", Data(count: 2 * mebibyte))
        #expect(throws: ZipError.suspiciousCompressionRatio("zeros.bin")) { try ZipArchive(data: ZipBuilder([real]).build()) }
    }

    @Test func razaoAltaAteUmMebibyteEhAceita() throws {
        // A conferência só vale acima de 1 MiB reais: entradas pequenas e muito repetitivas (um XML, por exemplo) passam.
        let zeros = Data(count: mebibyte)
        let zip = try archive(ZipBuilder.deflated("zeros.bin", zeros))
        #expect(try zip.data(named: "zeros.bin") == zeros)
    }

    // MARK: Cifrado, método, zip64

    @Test(arguments: [UInt16(0x0001), 0x0041, 0x0801])
    func entradaCifradaEhRecusada(_ flags: UInt16) {
        var item = ZipBuilder.stored("secreto.txt", "x")
        item.flags = flags
        #expect(throws: ZipError.encrypted("secreto.txt")) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func cifragemAESTambemEhRecusada() {
        // O WinZip AES marca o bit 0 e usa o método 99: a recusa por cifragem vem antes da de método.
        var item = ZipBuilder.stored("secreto.txt", "x")
        item.flags = 0x0001
        item.method = 99
        #expect(throws: ZipError.encrypted("secreto.txt")) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func metodoDiferenteDeGuardadoEDeflateEhRecusado() {
        var item = ZipBuilder.stored("a.bz2", "x")
        item.method = 12  // bzip2
        #expect(throws: ZipError.unsupportedMethod(name: "a.bz2", method: 12)) { try ZipArchive(data: ZipBuilder([item]).build()) }
    }

    @Test func marcasDeZip64SaoRecusadas() throws {
        let end = ZipBuilder.endRecordSize
        let base = ZipBuilder([ZipBuilder.stored("a.txt", "x")]).build()

        // 1) Contagem de entradas 0xFFFF no registro de fim.
        var count = base
        count.patchLE16(at: count.count - end + 10, 0xFFFF)
        #expect(throws: ZipError.zip64Unsupported) { try ZipArchive(data: count) }

        // 2) Deslocamento do diretório 0xFFFFFFFF.
        var offset = base
        offset.patchLE32(at: offset.count - end + 16, 0xFFFF_FFFF)
        #expect(throws: ZipError.zip64Unsupported) { try ZipArchive(data: offset) }

        // 3) Localizador zip64 (20 bytes) logo antes do registro de fim.
        var locator = Data(base.prefix(base.count - end))
        locator.appendLE32(0x0706_4b50)
        locator.append(Data(count: 16))
        locator.append(base.suffix(end))
        #expect(throws: ZipError.zip64Unsupported) { try ZipArchive(data: locator) }

        // 4) Campo extra 0x0001 numa entrada.
        var extra = ZipBuilder.stored("a.txt", "x")
        extra.extra = Data([0x01, 0x00, 0x00, 0x00])
        #expect(throws: ZipError.zip64Unsupported) { try ZipArchive(data: ZipBuilder([extra]).build()) }

        // 5) Tamanho 0xFFFFFFFF na entrada.
        var size = ZipBuilder.deflated("a.txt", "x")
        size.size = 0xFFFF_FFFF
        #expect(throws: ZipError.zip64Unsupported) { try ZipArchive(data: ZipBuilder([size]).build()) }
    }

    @Test func campoExtraQueNaoEhZip64EhIgnorado() throws {
        var item = ZipBuilder.stored("a.txt", "x")
        item.extra = Data([0x55, 0x54, 0x01, 0x00, 0x00])  // carimbo de hora estendido
        #expect(try ZipArchive(data: ZipBuilder([item]).build()).entries.count == 1)
    }

    // MARK: Diretório central

    @Test func diretorioCentralTruncadoEhRecusado() {
        let end = ZipBuilder.endRecordSize
        let base = ZipBuilder([ZipBuilder.stored("a.txt", "x"), ZipBuilder.stored("b.txt", "y")]).build()

        // Tamanho do diretório menor que as entradas que ele promete.
        var size = base
        size.patchLE32(at: size.count - end + 12, 40)
        #expect(throws: ZipError.truncatedDirectory) { try ZipArchive(data: size) }

        // O registro de fim promete mais entradas do que o diretório tem.
        var count = base
        count.patchLE16(at: count.count - end + 8, 3)
        count.patchLE16(at: count.count - end + 10, 3)
        #expect(throws: ZipError.truncatedDirectory) { try ZipArchive(data: count) }

        // Assinatura de entrada errada.
        var signature = base
        signature.patchLE32(at: Int(signature.readLE32(at: signature.count - 6)), 0x1234_5678)
        #expect(throws: ZipError.truncatedDirectory) { try ZipArchive(data: signature) }

        // Nome que passa do fim do diretório.
        var name = ZipBuilder([ZipBuilder.stored("a.txt", "x")]).build()
        name.patchLE16(at: Int(name.readLE32(at: name.count - 6)) + 28, 5000)
        #expect(throws: ZipError.truncatedDirectory) { try ZipArchive(data: name) }
    }

    @Test func diretorioCentralForaDoArquivoEhRecusado() {
        let end = ZipBuilder.endRecordSize
        let base = ZipBuilder([ZipBuilder.stored("a.txt", "x")]).build()

        var offset = base
        offset.patchLE32(at: offset.count - end + 16, 0x0010_0000)
        #expect(throws: ZipError.directoryOutOfBounds) { try ZipArchive(data: offset) }

        var size = base
        size.patchLE32(at: size.count - end + 12, 0x0010_0000)
        #expect(throws: ZipError.directoryOutOfBounds) { try ZipArchive(data: size) }
    }

    @Test func variosDiscosSaoRecusados() {
        var data = ZipBuilder([ZipBuilder.stored("a.txt", "x")]).build()
        data.patchLE16(at: data.count - ZipBuilder.endRecordSize + 4, 1)
        #expect(throws: ZipError.notAZip) { try ZipArchive(data: data) }
    }
}
