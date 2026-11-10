import Foundation
import Testing

@testable import Mural

/// Comandos de mentira: guardam o que o painel pediu ao `PDFView`.
@MainActor
private final class ReadingRecorder {
    var visitedPages: [Int] = []

    var commands: PDFReadingCommands {
        PDFReadingCommands(goToPage: { [self] in visitedPages.append($0) })
    }
}

/// Dono de mentira dos comandos (o `PDFKitView.Coordinator`).
private final class ReadingOwner {}

/// As ferramentas de leitura da página de PDF: painel, páginas e a ligação com o `PDFView`.
@MainActor
@Suite("Ferramentas de leitura do PDF")
struct ReadingToolsTests {
    @Test("O painel abre e fecha pelo botão e pelo menu")
    func panelToggles() {
        let tools = ReadingTools()
        #expect(!tools.isPanelOpen)
        tools.togglePanel()
        #expect(tools.isPanelOpen)
        tools.togglePanel()
        #expect(!tools.isPanelOpen)
    }

    @Test("Trocar de página fecha o painel e não apaga o que o documento já entregou")
    func resetClosesThePanelOnly() {
        let tools = ReadingTools()
        tools.setDocument(pageCount: 3)
        tools.open()
        tools.reset()
        #expect(!tools.isPanelOpen)
        #expect(tools.pageCount == 3)
    }

    @Test("Clicar numa página leva o PDF até ela, e índice fora do documento é ignorado")
    func goToPageUsesTheAttachedCommands() {
        let tools = ReadingTools()
        let recorder = ReadingRecorder()
        let owner = ReadingOwner()
        tools.attachPDF(recorder.commands, owner: owner)
        tools.setDocument(pageCount: 3)
        #expect(tools.hasDocument)
        tools.goToPage(2)
        tools.goToPage(3)
        tools.goToPage(-1)
        #expect(recorder.visitedPages == [2])
    }

    @Test("O sumário chega com o documento; sem páginas ele não vale, e a saída do dono o limpa")
    func outlineFollowsTheDocument() {
        let tools = ReadingTools()
        let owner = ReadingOwner()
        tools.attachPDF(ReadingRecorder().commands, owner: owner)
        let entries = [
            PDFOutlineEntry(id: 0, title: "Capítulo 1", level: 0, pageIndex: 0),
            PDFOutlineEntry(id: 1, title: "Seção 1.1", level: 1, pageIndex: 1),
        ]
        tools.setDocument(outline: entries, pageCount: 3)
        #expect(tools.outline == entries)
        tools.setDocument(outline: entries, pageCount: 0)
        #expect(tools.outline.isEmpty, "documento que não abriu não tem sumário")
        tools.setDocument(outline: entries, pageCount: 3)
        tools.detachPDF(owner: owner)
        #expect(tools.outline.isEmpty)
        #expect(tools.pageCount == 0)
    }

    @Test("A saída de um PDF antigo não apaga os comandos do novo; a do dono limpa tudo")
    func detachOnlyByTheOwner() {
        let tools = ReadingTools()
        let recorder = ReadingRecorder()
        let old = ReadingOwner()
        let current = ReadingOwner()
        tools.attachPDF(recorder.commands, owner: current)
        tools.setDocument(pageCount: 2)
        tools.detachPDF(owner: old)
        tools.goToPage(1)
        #expect(recorder.visitedPages == [1])
        tools.detachPDF(owner: current)
        #expect(tools.pageCount == 0)
        #expect(!tools.hasDocument)
        tools.goToPage(0)
        #expect(recorder.visitedPages == [1])
    }
}
