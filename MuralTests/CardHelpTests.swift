import AppKit
import SwiftUI
import Testing

@testable import Mural

/// A dica de ponteiro do cartão (o título dado a uma foto ou vídeo) entra e sai sem remontar o cartão: remontado, ele perde o
/// estado (ponteiro em cima, prévia do vídeo, miniatura carregada) só porque a pessoa deu ou tirou um título.
@Suite("Dica do cartão")
@MainActor
struct CardHelpTests {
    /// Conta quantas vezes a view de baixo apareceu: cada remontagem é uma aparição nova.
    @MainActor
    final class Appearances {
        var count = 0
    }

    private struct Probe: View {
        let appearances: Appearances

        var body: some View {
            Color.red.onAppear { appearances.count += 1 }
        }
    }

    @Test("Dar e tirar o título não remonta o cartão")
    func titleDoesNotRemount() async throws {
        let appearances = Appearances()
        func card(_ title: String?) -> some View {
            Probe(appearances: appearances).helpIfPresent(title).frame(width: 120, height: 120)
        }
        let host = NSHostingView(rootView: card(nil))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 120, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        func draw() async throws {
            for _ in 0..<5 {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(30))
            }
        }

        try await draw()
        #expect(appearances.count == 1)
        host.rootView = card("Praia de manhã")
        try await draw()
        host.rootView = card(nil)
        try await draw()

        #expect(appearances.count == 1, "o cartão remontou ao ganhar ou perder o título")
    }
}
