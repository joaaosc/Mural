import AppKit
import SwiftUI
import Testing
import WebKit

@testable import Mural

/// O leitor de livros de ponta a ponta, com uma `WebPage` de verdade e um EPUB montado no teste: a regra de navegação
/// (`BookNavigationDecider`) só deixa passar o capítulo que o leitor pediu, e isto prova que, com ela, o livro CARREGA, vira
/// as páginas, passa ao capítulo seguinte e volta.
///
/// A página fica numa janela do app, atrás das outras (como em `LinkPagePreviewTests`): o WebKit só tem largura de área visível
/// dentro de uma janela, e sem largura o leitor não mede nem pagina. Nenhuma espera é sem prazo: um livro que não carrega
/// reprova o teste em vez de travar a rodada.
@Suite("Leitor de livros: carga e viradas", .serialized)
@MainActor
struct BookPageControllerLoadTests {
    private static let viewport = LiveBookConfig.viewport
    private static let deadline = LiveBookConfig.deadline

    // MARK: Carga e viradas

    @Test("O livro carrega, vira as páginas, passa ao capítulo 2 e volta ao fim do capítulo 1")
    func bookLoadsAndTurnsAcrossChapters() async throws {
        let book = try await LiveBook.open()
        defer { book.close() }
        let controller = book.controller
        let page = book.page

        // Capítulo 1: fase de leitura, título do documento certo e várias páginas medidas.
        #expect(controller.phase == .reading)
        #expect(controller.chapterCount == 2)
        #expect(controller.chapterIndex == 0)
        #expect(page.title == "Capítulo um", "título do documento: \(String(describing: page.title))")
        #expect(page.url?.lastPathComponent == "cap1.xhtml", "\(String(describing: page.url))")
        let chapter1Pages = controller.pageCount
        #expect(chapter1Pages > 1, "o capítulo 1 devia ter várias páginas: \(chapter1Pages)")
        #expect(controller.pageIndex == 0)
        #expect(!controller.canGoBack)
        #expect(controller.canGoForward)

        // Vira as páginas até passar ao capítulo 2 (nunca mais que o dobro das páginas: a conta não pode girar em falso).
        var turns = 0
        while controller.chapterIndex == 0, turns < chapter1Pages * 2 {
            let before = (controller.chapterIndex, controller.pageIndex)
            controller.turn(forward: true)
            await waitUntil("a virada \(turns + 1) terminar", timeout: Self.deadline) {
                !controller.isSettling && (controller.chapterIndex, controller.pageIndex) != before
            }
            turns += 1
        }
        #expect(controller.chapterIndex == 1, "depois de \(turns) viradas ainda no capítulo \(controller.chapterIndex + 1)")
        #expect(turns > 1, "as viradas andam página a página antes de passar de capítulo: \(turns)")
        await waitUntil("o capítulo 2 aparecer e ser paginado", timeout: Self.deadline) {
            !controller.isSettling && controller.pageCount > 1 && page.title == "Capítulo dois"
        }
        #expect(page.url?.lastPathComponent == "cap2.xhtml", "\(String(describing: page.url))")
        #expect(controller.pageIndex == 0)
        #expect(controller.canGoBack)

        // Volta: do começo do capítulo 2 ao fim do capítulo 1.
        controller.turn(forward: false)
        await waitUntil("voltar ao capítulo 1", timeout: Self.deadline) {
            !controller.isSettling && controller.chapterIndex == 0 && page.title == "Capítulo um" && controller.pageCount > 1
        }
        #expect(page.url?.lastPathComponent == "cap1.xhtml", "\(String(describing: page.url))")
        #expect(controller.pageIndex == controller.pageCount - 1, "voltar de um capítulo cai na última página do anterior")
        #expect(controller.phase == .reading)
    }
}

/// Medidas e prazos comuns dos testes do leitor.
@MainActor
private enum LiveBookConfig {
    static let viewport = CGSize(width: 800, height: 600)
    static let deadline = Duration.seconds(20)
    static let style = BookReaderStyle(paper: .white, isDark: false, textScale: 1, pagesPerSpread: 1)
}

/// Um livro aberto no leitor, com a página numa janela atrás das outras.
@MainActor
private final class LiveBook {
    let controller: BookPageController
    let root: URL
    let page: WebPage
    private let window: NSWindow
    private let opening: Task<Void, Never>

    private init(root: URL, page: WebPage, window: NSWindow, opening: Task<Void, Never>, controller: BookPageController) {
        self.controller = controller
        self.root = root
        self.page = page
        self.window = window
        self.opening = opening
    }

    /// Abre o livro de teste e espera o capítulo 1 aparecer paginado.
    static func open() async throws -> LiveBook {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BookLoad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let epub = try BookTestEpub.make(in: root)
        let controller = BookPageController()
        let opening = Task { await controller.open(fileURL: epub, itemID: UUID(), start: nil, style: LiveBookConfig.style) }
        // A janela entra assim que a `WebPage` existe, antes de o capítulo terminar de carregar (como a tela do app faz).
        while controller.page == nil, controller.phase == .loading { await Task.yield() }
        guard let page = controller.page else {
            opening.cancel()
            try? FileManager.default.removeItem(at: root)
            throw LiveBookError.didNotOpen("a fase ficou \(controller.phase)")
        }
        let size = LiveBookConfig.viewport
        let hosting = NSHostingView(rootView: WebView(page).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderBack(nil)

        await waitUntil("o capítulo 1 aparecer e ser paginado", timeout: LiveBookConfig.deadline) {
            controller.phase == .reading && !controller.isSettling && controller.pageCount > 1
        }
        guard controller.phase == .reading, controller.pageCount > 1 else {
            controller.stop()
            window.close()
            opening.cancel()
            try? FileManager.default.removeItem(at: root)
            throw LiveBookError.didNotOpen("fase \(controller.phase), \(controller.pageCount) páginas")
        }
        return LiveBook(root: root, page: page, window: window, opening: opening, controller: controller)
    }

    func close() {
        controller.stop()
        window.close()
        opening.cancel()
        try? FileManager.default.removeItem(at: root)
    }
}

private enum LiveBookError: Error, CustomStringConvertible {
    case didNotOpen(String)
    var description: String {
        switch self {
        case .didNotOpen(let reason): "o livro não abriu: \(reason)"
        }
    }
}
