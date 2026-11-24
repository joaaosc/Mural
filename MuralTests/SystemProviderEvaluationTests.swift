import AppKit
import MuralKit
import SwiftUI
import XCTest

@testable import Mural

// As contagens de avaliação só existem em DEBUG: sem isto o alvo de testes não compila em Release.
#if DEBUG

/// Os apps Lembretes e Calendário avisam qualquer mudança (um lembrete marcado em outro aparelho, um evento novo). Cada aviso
/// refazia a raiz do mural e, com ela, o corpo de todos os cartões, mesmo num mural sem lembrete nem evento.
///
/// É XCTest pelo mesmo motivo de `ThemeEvaluationTests`: as contagens são do app inteiro, e o XCTest roda um teste por vez.
final class SystemProviderEvaluationTests: XCTestCase {
    private static let noteCount = 50

    @MainActor
    func testRemindersChangeDoesNotReevaluateTheCards() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralProviders-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Avisos")
        let opened = try await library.open(route)
        var snapshot = try XCTUnwrap(opened)
        snapshot.board = Board(
            items: (0..<Self.noteCount).map { index in
                BoardItem(
                    kind: .text, title: "Nota \(index)",
                    position: BoardPoint(x: 40 + 260 * Double(index % 10), y: 40 + 260 * Double(index / 10)))
            })
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)

        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        let reminders = FakeReminders()
        session.reminders = reminders
        session.restorationTimeout = .seconds(60)
        await session.load()
        let mounted = Theme.evaluations.cards
        let host = NSHostingView(rootView: RootView(session: session))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_240, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        // Sem as notas na tela o resto do teste passaria sem provar nada.
        try await draw(host) { session.restorationPhase == .ready && Theme.evaluations.cards - mounted >= 10 }
        try await settle(host)
        XCTAssertGreaterThanOrEqual(Theme.evaluations.cards - mounted, 10, "as notas deveriam estar na tela")

        let before = Theme.evaluations.cards
        let rootBefore = RootView.loadedEvaluations
        for _ in 0..<3 {
            reminders.simulateChange()
            try await settle(host)
        }
        XCTAssertEqual(Theme.evaluations.cards - before, 0, "corpos de cartão reavaliados pelos avisos do app Lembretes")
        XCTAssertEqual(RootView.loadedEvaluations - rootBefore, 0, "a raiz do mural refeita pelos avisos do app Lembretes")
        await session.handleWindowWillClose()
    }

    /// Desenha até `condition` valer, no máximo 12 s (a máquina pode estar ocupada).
    @MainActor
    private func draw(_ host: NSView, until condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Desenha até as contagens (dos cartões e da raiz) pararem de mudar.
    @MainActor
    private func settle(_ host: NSView) async throws {
        var last = (Theme.evaluations, RootView.loadedEvaluations)
        var stable = 0
        for _ in 0..<100 where stable < 5 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
            let now = (Theme.evaluations, RootView.loadedEvaluations)
            stable = now == last ? stable + 1 : 0
            last = now
        }
    }
}

#endif
