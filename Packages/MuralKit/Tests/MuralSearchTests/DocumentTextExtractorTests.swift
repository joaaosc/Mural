import Foundation
import MuralBook
import Testing

@testable import MuralSearch

struct DocumentTextExtractorTests {
    private func directory() throws -> URL { try DocumentFixtures.makeDirectory() }

    // MARK: PDF

    @Test func pdfDevolveUmPedacoPorPaginaComORotuloDaPagina() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["Primeira   página  de teste", "Segunda página fala de coração"], to: url)

        let text = try DocumentTextExtractor.extract(from: url, kind: .pdf)

        #expect(text.kind == .pdf)
        #expect(text.segments.map(\.index) == [0, 1])
        #expect(text.segments.map(\.label) == ["1", "2"])
        // Espaços repetidos viram um só.
        #expect(text.segments[0].text == "Primeira página de teste")
        #expect(text.segments[1].text.contains("coração"))
        #expect(!text.isTruncated)
    }

    @Test func pdfParaNoTetoDePaginasEAvisaQueCortou() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["um", "dois", "tres", "quatro"], to: url)
        var limits = DocumentTextExtractor.Limits()
        limits.maxUnits = 2

        let text = try DocumentTextExtractor.extract(from: url, kind: .pdf, limits: limits)

        #expect(text.segments.map(\.text) == ["um", "dois"])
        #expect(text.isTruncated)
        // Teto de páginas corta sempre no mesmo ponto: pode ir para o cache.
        #expect(!text.wasCutByTime)
    }

    @Test func pdfCortaNoTetoDeBytesSemPartirCaractere() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["abcdef", "ghijkl"], to: url)
        var limits = DocumentTextExtractor.Limits()
        limits.maxTextBytes = 9

        let text = try DocumentTextExtractor.extract(from: url, kind: .pdf, limits: limits)

        #expect(text.segments.map(\.text) == ["abcdef", "ghi"])
        #expect(text.isTruncated)
        #expect(!text.wasCutByTime)
        #expect(text.textBytes <= 9)
    }

    @Test func pdfNoTetoDeTempoVoltaSemTextoEMarcadoComoCortado() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["um"], to: url)
        var limits = DocumentTextExtractor.Limits()
        limits.maxDuration = .zero

        let text = try DocumentTextExtractor.extract(from: url, kind: .pdf, limits: limits)

        #expect(text.segments.isEmpty)
        #expect(text.isTruncated)
        #expect(text.wasCutByTime)
    }

    @Test func pdfComSenhaOuSemPermissaoDeCopiaNaoDaTextoNemErro() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let locked = folder.appendingPathComponent("senha.pdf")
        DocumentFixtures.writePDF(["segredo"], to: locked, userPassword: "abc")
        let noCopy = folder.appendingPathComponent("semcopia.pdf")
        DocumentFixtures.writePDF(["segredo"], to: noCopy, allowsCopying: false)

        #expect(try DocumentTextExtractor.extract(from: locked, kind: .pdf).segments.isEmpty)
        #expect(try DocumentTextExtractor.extract(from: noCopy, kind: .pdf).segments.isEmpty)
    }

    @Test func arquivoIlegivelOuInexistenteNaoDaTextoNemErro() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let garbage = folder.appendingPathComponent("lixo.pdf")
        try Data("isto não é um PDF".utf8).write(to: garbage)
        let brokenEPUB = folder.appendingPathComponent("lixo.epub")
        try Data("isto não é um zip".utf8).write(to: brokenEPUB)

        #expect(try DocumentTextExtractor.extract(from: garbage, kind: .pdf).segments.isEmpty)
        #expect(try DocumentTextExtractor.extract(from: brokenEPUB, kind: .epub).segments.isEmpty)
        #expect(try DocumentTextExtractor.extract(from: folder.appendingPathComponent("nada.pdf"), kind: .pdf).segments.isEmpty)
    }

    @Test func arquivoMaiorQueOTetoNemEAberto() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["um"], to: url)
        var limits = DocumentTextExtractor.Limits()
        limits.maxFileBytes = 10

        #expect(try DocumentTextExtractor.extract(from: url, kind: .pdf, limits: limits).segments.isEmpty)
    }

    @Test func tarefaCanceladaLancaCancellationErrorEmVezDeDevolverTextoParcial() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.pdf")
        DocumentFixtures.writePDF(["um", "dois"], to: url)
        // A tarefa só começa a extrair depois de cancelada; sem isso o cancelamento correria contra o início.
        let task = Task { () throws -> DocumentText in
            while !Task.isCancelled { await Task.yield() }
            return try DocumentTextExtractor.extract(from: url, kind: .pdf)
        }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
    }

    // MARK: EPUB

    @Test func epubDevolveUmPedacoPorCapituloComOTituloDoSumario() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.epub")
        try DocumentFixtures.writeEPUB(
            chapters: [("Começo", "Era uma vez   um dragão."), ("Fim", "E viveram felizes.")], to: url)

        let text = try DocumentTextExtractor.extract(from: url, kind: .epub)

        #expect(text.kind == .epub)
        #expect(text.segments.map(\.index) == [0, 1])
        #expect(text.segments.map(\.label) == ["Começo", "Fim"])
        #expect(text.segments[0].text == "Começo Era uma vez um dragão.")
        #expect(!text.isTruncated)
    }

    @Test func epubParaNoTetoDeCapitulos() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.epub")
        try DocumentFixtures.writeEPUB(chapters: [("A", "um"), ("B", "dois"), ("C", "tres")], to: url)
        var limits = DocumentTextExtractor.Limits()
        limits.maxUnits = 1

        let text = try DocumentTextExtractor.extract(from: url, kind: .epub, limits: limits)

        #expect(text.segments.map(\.label) == ["A"])
        #expect(text.isTruncated)
    }

    @Test func epubMarcaComoTruncadoCapituloQuePassaDoTetoDeTexto() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.epub")
        let body = String(repeating: "palavra ", count: EpubText.maxTextBytes / 8 + 1)
        try DocumentFixtures.writeEPUB(chapters: [("A", body)], to: url)

        let text = try DocumentTextExtractor.extract(from: url, kind: .epub)

        #expect(text.segments.count == 1)
        #expect(text.isTruncated)
    }

    @Test func epubComProtecaoNaoDaTextoNemErro() throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.epub")
        try DocumentFixtures.writeEPUB(chapters: [("A", "segredo")], extra: ["META-INF/rights.xml": "<rights/>"], to: url)

        #expect(try DocumentTextExtractor.extract(from: url, kind: .epub).segments.isEmpty)
    }
}
