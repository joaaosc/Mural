import Foundation
import Testing

@testable import MuralBook

struct ZipWriteTests {
    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func pastaComSubpastasVaiEVolta() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Livro.epub")
            let binary = Data((0..<3000).map { UInt8(truncatingIfNeeded: $0 &* 13) })
            try write("application/epub+zip", to: folder.appendingPathComponent("mimetype"))
            try write("<container/>", to: folder.appendingPathComponent("META-INF/container.xml"))
            try write("<package/>", to: folder.appendingPathComponent("OEBPS/content.opf"))
            try write("capítulo um", to: folder.appendingPathComponent("OEBPS/Text/cap 1.xhtml"))
            try FileManager.default.createDirectory(
                at: folder.appendingPathComponent("OEBPS/Images"), withIntermediateDirectories: true)
            try binary.write(to: folder.appendingPathComponent("OEBPS/Images/capa.png"))
            try write("vazia", to: folder.appendingPathComponent("OEBPS/Vazia/.gitkeep"))
            try Data().write(to: folder.appendingPathComponent("OEBPS/zero.txt"))
            try write("lixo do Finder", to: folder.appendingPathComponent("OEBPS/.DS_Store"))

            let destination = root.appendingPathComponent("Livro.zip")
            try ZipArchive.writeStored(folder: folder, to: destination)
            let zip = try ZipArchive(url: destination)

            #expect(
                Set(zip.entries.map(\.name)) == [
                    "mimetype", "META-INF/container.xml", "OEBPS/content.opf", "OEBPS/Text/cap 1.xhtml", "OEBPS/Images/capa.png",
                    "OEBPS/Vazia/.gitkeep", "OEBPS/zero.txt",
                ])
            #expect(zip.entries.allSatisfy { $0.method == .stored && $0.compressedSize == $0.size })
            #expect(try zip.data(named: "mimetype") == Data("application/epub+zip".utf8))
            #expect(try zip.data(named: "OEBPS/Text/cap 1.xhtml") == Data("capítulo um".utf8))
            #expect(try zip.data(named: "OEBPS/Images/capa.png") == binary)
            #expect(try zip.data(named: "OEBPS/zero.txt").isEmpty)
        }
    }

    @Test func mimetypeEhAPrimeiraEntradaMesmoComNomesQueOrdenamAntes() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Livro")
            // "META-INF" e "A" ordenam antes de "mimetype" no alfabeto; a entrada `mimetype` tem de vir primeiro mesmo assim.
            try write("application/epub+zip", to: folder.appendingPathComponent("mimetype"))
            try write("x", to: folder.appendingPathComponent("META-INF/container.xml"))
            try write("x", to: folder.appendingPathComponent("A.txt"))
            try write("x", to: folder.appendingPathComponent("z.txt"))

            let destination = root.appendingPathComponent("Livro.zip")
            try ZipArchive.writeStored(folder: folder, to: destination)
            let zip = try ZipArchive(url: destination)
            #expect(zip.entries.first?.name == "mimetype")

            // Nos bytes: o primeiro cabeçalho local começa no deslocamento 0, com o nome logo depois dos 30 bytes fixos.
            let bytes = try Data(contentsOf: destination)
            #expect(bytes.readLE32(at: 0) == 0x0403_4b50)
            #expect(Data(bytes[30..<38]) == Data("mimetype".utf8))
            #expect(Data(bytes[38..<58]) == Data("application/epub+zip".utf8))
        }
    }

    @Test func resultadoEhSempreOMesmoParaAMesmaPasta() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Livro")
            try write("application/epub+zip", to: folder.appendingPathComponent("mimetype"))
            try write("a", to: folder.appendingPathComponent("b/c.txt"))
            try write("a", to: folder.appendingPathComponent("a/c.txt"))
            let first = root.appendingPathComponent("1.zip")
            let second = root.appendingPathComponent("2.zip")
            try ZipArchive.writeStored(folder: folder, to: first)
            try ZipArchive.writeStored(folder: folder, to: second)
            #expect(try Data(contentsOf: first) == Data(contentsOf: second))
        }
    }

    @Test func atalhoSimbolicoNaoEhSeguido() throws {
        try withTemporaryDirectory { root in
            let outside = root.appendingPathComponent("fora")
            try write("segredo", to: outside.appendingPathComponent("segredo.txt"))
            try write("alheio", to: outside.appendingPathComponent("sub/alheio.txt"))

            let folder = root.appendingPathComponent("Livro")
            try write("application/epub+zip", to: folder.appendingPathComponent("mimetype"))
            try write("dentro", to: folder.appendingPathComponent("dentro.txt"))
            let fileManager = FileManager.default
            try fileManager.createSymbolicLink(
                at: folder.appendingPathComponent("atalho.txt"), withDestinationURL: outside.appendingPathComponent("segredo.txt"))
            try fileManager.createSymbolicLink(at: folder.appendingPathComponent("atalho-pasta"), withDestinationURL: outside)

            let destination = root.appendingPathComponent("Livro.zip")
            try ZipArchive.writeStored(folder: folder, to: destination)
            let zip = try ZipArchive(url: destination)
            #expect(Set(zip.entries.map(\.name)) == ["mimetype", "dentro.txt"])
        }
    }

    @Test func pastaRaizQueEhAtalhoSimbolicoEhRecusada() throws {
        try withTemporaryDirectory { root in
            let real = root.appendingPathComponent("Real")
            try write("alheio", to: real.appendingPathComponent("alheio.txt"))
            let link = root.appendingPathComponent("Atalho")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

            let destination = root.appendingPathComponent("saida.zip")
            #expect(throws: ZipError.unsafeName("Atalho")) { try ZipArchive.writeStored(folder: link, to: destination) }
            // O mesmo atalho informado com barra final (como vem de um seletor de pastas).
            let withSlash = URL(fileURLWithPath: link.path + "/")
            #expect(throws: ZipError.unsafeName("Atalho")) { try ZipArchive.writeStored(folder: withSlash, to: destination) }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func destinoDentroDaPastaEhRecusado() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Livro")
            try write("x", to: folder.appendingPathComponent("a.txt"))
            #expect(throws: ZipError.destinationInsideFolder) {
                try ZipArchive.writeStored(folder: folder, to: folder.appendingPathComponent("saida.zip"))
            }
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("saida.zip").path))
        }
    }

    @Test func pastaInexistenteEhErro() throws {
        try withTemporaryDirectory { root in
            #expect(throws: ZipError.unreadable("ausente")) {
                try ZipArchive.writeStored(
                    folder: root.appendingPathComponent("ausente"), to: root.appendingPathComponent("saida.zip"))
            }
        }
    }

    @Test func profundidadeExcessivaEhRecusadaAntesDeCriarOZip() throws {
        try withTemporaryDirectory { root in
            var folder = root.appendingPathComponent("Livro", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for _ in 0..<65 {
                folder = folder.appendingPathComponent("x", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try Data("x".utf8).write(to: folder.appendingPathComponent("cap.xhtml"))
            let destination = root.appendingPathComponent("saida.zip")

            #expect(throws: ZipError.tooManyEntries) {
                try ZipArchive.writeStored(folder: root.appendingPathComponent("Livro"), to: destination)
            }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func pastaSemArquivosGeraZipVazio() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Vazia")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = root.appendingPathComponent("vazia.zip")
            try ZipArchive.writeStored(folder: folder, to: destination)
            #expect(try ZipArchive(url: destination).entries.isEmpty)
        }
    }

    // MARK: Tetos

    @Test func maisDeDezMilArquivosSaoRecusadosSemCriarOArquivo() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Muitos")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for index in 0...10_000 {
                try Data().write(to: folder.appendingPathComponent("f\(index)"))
            }
            let destination = root.appendingPathComponent("muitos.zip")
            #expect(throws: ZipError.tooManyEntries) { try ZipArchive.writeStored(folder: folder, to: destination) }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func arquivoMaiorQueOTetoEhRecusadoAntesDeSerLido() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Grande")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Arquivo esparso: 64 MiB + 1 declarados, quase nada em disco.
            let big = folder.appendingPathComponent("grande.bin")
            #expect(FileManager.default.createFile(atPath: big.path, contents: nil))
            let handle = try FileHandle(forWritingTo: big)
            try handle.truncate(atOffset: UInt64(ZipArchive.Limits.maxEntrySize + 1))
            try handle.close()

            let destination = root.appendingPathComponent("grande.zip")
            #expect(throws: ZipError.entryTooLarge("grande.bin")) { try ZipArchive.writeStored(folder: folder, to: destination) }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func somaAcimaDoTetoEhRecusada() throws {
        try withTemporaryDirectory { root in
            let folder = root.appendingPathComponent("Soma")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Nove arquivos esparsos de 64 MiB somam 576 MiB, acima dos 512 MiB; cada um sozinho está dentro do teto.
            for index in 0..<9 {
                let file = folder.appendingPathComponent("f\(index).bin")
                #expect(FileManager.default.createFile(atPath: file.path, contents: nil))
                let handle = try FileHandle(forWritingTo: file)
                try handle.truncate(atOffset: UInt64(ZipArchive.Limits.maxEntrySize))
                try handle.close()
            }
            #expect(throws: ZipError.totalTooLarge) {
                try ZipArchive.writeStored(folder: folder, to: root.appendingPathComponent("soma.zip"))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("soma.zip").path))
        }
    }
}
