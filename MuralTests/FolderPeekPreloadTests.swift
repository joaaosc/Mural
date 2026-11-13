import AppKit
import SwiftUI
import Testing
import os

@testable import Mural

/// A prévia de uma pasta é montada invisível (opacidade 0) durante a espera da intenção (`FolderFocus.arriving`), para o custo
/// de montar e desenhar os cartões cair antes da entrada. Isso só adianta o desenho se o SwiftUI desenha uma view com opacidade
/// 0. Um `Canvas` conta as vezes em que o desenho dele roda, numa janela atrás das outras.
@Suite("Prévia montada antes da entrada")
@MainActor
struct FolderPeekPreloadTests {
    @Test("Uma view com opacidade 0, sem cliques e fora da acessibilidade, já é desenhada")
    func invisibleViewIsDrawn() async throws {
        let draws = OSAllocatedUnfairLock(initialState: 0)
        let content = Canvas { context, size in
            draws.withLock { $0 += 1 }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.red))
        }
        .frame(width: 40, height: 40)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .frame(width: 80, height: 80)
        let host = NSHostingView(rootView: content)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 80, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
        // Se um dia o SwiftUI deixar de desenhar o que está com opacidade 0, a montagem antecipada da prévia perde o ganho do
        // desenho: subir a opacidade dela para o menor valor que ainda desenhe, ou tirar a montagem.
        #expect(draws.withLock { $0 } > 0, "o SwiftUI não desenhou a view com opacidade 0")
    }
}
