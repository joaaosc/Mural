import AppKit
import Testing
import WebKit

@testable import Mural

/// Quem fica com as teclas do leitor de livros: a página só vira com ← → e espaço quando o foco está no livro ou em lugar nenhum.
@Suite("Teclas do leitor de livros")
@MainActor
struct BookPageInputTests {
    private func window() -> NSWindow {
        NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    }

    private func owns(_ responder: NSResponder?, in window: NSWindow, tabbing: Bool = false) -> Bool {
        BookPageInput.InputView.pageOwnsKeys(firstResponder: responder, window: window, isKeyboardNavigating: tabbing)
    }

    @Test("Sem foco em nada ou com o foco na janela, a página fica com a tecla")
    func windowOrNothing() {
        let window = window()
        #expect(owns(nil, in: window))
        #expect(owns(window, in: window))
    }

    @Test("Foco no livro (o WKWebView ou uma vista dentro dele), a página fica com a tecla, mesmo com a Tab em uso")
    func focusInsideBook() {
        let window = window()
        let web = WKWebView(frame: .zero)
        let inner = NSView()
        web.addSubview(inner)
        #expect(owns(web, in: window, tabbing: true))
        #expect(owns(inner, in: window, tabbing: true))
    }

    @Test("Botão, campo e texto ficam com a tecla: espaço aciona o botão focado")
    func controlsKeepTheirKeys() {
        let window = window()
        #expect(!owns(NSButton(title: "Voltar", target: nil, action: nil), in: window))
        #expect(!owns(NSTextField(), in: window))
        #expect(!owns(NSTextView(), in: window))
        #expect(!owns(NSTableView(), in: window))
    }

    @Test("Foco numa vista comum (a raiz do SwiftUI): é da página, a não ser que a pessoa ande pelos controles com a Tab")
    func hostingViewDependsOnTab() {
        let window = window()
        let root = NSView()
        #expect(owns(root, in: window))
        #expect(!owns(root, in: window, tabbing: true))
    }
}
