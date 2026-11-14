import AppKit
import MuralKit
import SwiftUI
import XCTest

@testable import Mural

// As contagens de avaliação só existem em DEBUG: sem isto o alvo de testes não compila em Release.
#if DEBUG

/// A cor do tema mora em folhas: mudar o tema refaz as folhas de cor, e não o corpo dos cartões (um cartão refeito mede o texto
/// de novo) nem o do mural. Com o mural cheio, era esse trabalho que engasgava ao arrastar a roda de cor do tema próprio.
///
/// É XCTest de propósito: o tema e as contagens são do app inteiro, e o XCTest roda um teste por vez, fora da rodada paralela
/// dos outros testes. Lado a lado com eles, outro teste veria o tema próprio ligado ou somaria avaliações de outro mural.
/// As folhas são contadas por baixo (pelo menos uma por nota): uma janela esquecida na tela por outro teste só somaria.
final class ThemeEvaluationTests: XCTestCase {
    private static let noteCount = 12

    /// O que um passo do tema reavaliou.
    private struct Step: Equatable {
        var cards = 0
        var fills = 0
        var emphasis = 0
        var canvas = 0
    }

    @MainActor
    func testRecipeStepsReevaluateTheColorLeavesAndNoCardBody() async throws {
        let steps = try await recipeSteps()
        XCTAssertEqual(steps.map(\.cards), [0, 0, 0, 0], "corpos de cartão reavaliados a cada passo do tema")
        XCTAssertTrue(steps.allSatisfy { $0.fills >= Self.noteCount }, "folhas de cor reavaliadas a cada passo: \(steps.map(\.fills))")
        XCTAssertEqual(steps.map(\.canvas), [0, 0, 0, 0], "o corpo do mural foi reavaliado")
    }

    @MainActor
    func testUndimmedCardsDoNotReadTheCanvasColor() async throws {
        let steps = try await recipeSteps()
        XCTAssertEqual(steps.map(\.emphasis), [0, 0, 0, 0], "leituras da cor do mural pelo esmaecer a cada passo do tema")
    }

    /// Monta um mural só de notas, com o tema próprio ligado, e muda a receita quatro vezes, contando o que cada passo reavaliou.
    @MainActor
    private func recipeSteps() async throws -> [Step] {
        let store = ThemeStore.shared
        let original = store.customRecipe
        store.activate(boardTheme: ThemePalette.custom.rawValue)
        defer {
            store.previewCustomRecipe(original)
            store.activate(boardTheme: nil)
        }
        let notes = (0..<Self.noteCount).map { index in
            BoardItem(
                kind: .text, title: "Nota \(index)",
                position: BoardPoint(x: 40 + 150 * Double(index % 4), y: 40 + 130 * Double(index / 4)))
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralThemeEvaluation-\(UUID().uuidString)")
        let model = BoardModel(board: Board(items: notes), store: BoardStore(directory: directory), persistence: .deferred)
        let focus = FolderFocus()
        // Como a sessão de um mural novo: o mural rola até o começo do conteúdo. Sem isto a área útil fica na folga em volta
        // do mural, longe das notas, e nenhuma é montada.
        let zoom = CanvasZoomController()
        zoom.configure(workspace: CanvasWorkspaceState())
        let unmounted = Theme.evaluations.cards
        let host = NSHostingView(rootView: ThemeCanvasHost(model: model, focus: focus, zoom: zoom))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        // O mural só monta os cartões depois de medir a área útil. Sem as notas na tela o resto do teste passaria sem provar nada.
        try await draw(host) { Theme.evaluations.cards - unmounted >= Self.noteCount }
        try await settle(host, focus)
        XCTAssertGreaterThanOrEqual(Theme.evaluations.cards - unmounted, Self.noteCount, "as notas deveriam estar na tela")

        var steps: [Step] = []
        for hue in [20.0, 110, 200, 290] { steps.append(try await step(hue: hue, on: host, focus)) }
        return steps
    }

    /// Muda a receita do tema próprio e conta o que foi reavaliado até a janela assentar.
    @MainActor
    private func step(hue: Double, on host: NSView, _ focus: FolderFocus) async throws -> Step {
        let theme = Theme.evaluations
        let canvas = focus.evaluations.canvas
        ThemeStore.shared.previewCustomRecipe(PaletteRecipe(hue: hue, saturation: 0.4, depth: 0.3))
        // A mudança chega às views numa volta seguinte do laço de eventos, e não na hora: espera as notas reagirem (pela folha
        // de papel de cada uma, ou pelo corpo, se ele lesse a cor) e só então as contagens pararem.
        try await draw(host) {
            let now = Theme.evaluations
            return now.fills - theme.fills >= Self.noteCount || now.cards - theme.cards >= Self.noteCount
        }
        try await settle(host, focus)
        let now = Theme.evaluations
        return Step(
            cards: now.cards - theme.cards, fills: now.fills - theme.fills, emphasis: now.emphasis - theme.emphasis,
            canvas: focus.evaluations.canvas - canvas)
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

    /// Desenha até as contagens pararem de mudar.
    @MainActor
    private func settle(_ host: NSView, _ focus: FolderFocus) async throws {
        var last = (Theme.evaluations, focus.evaluations)
        var stable = 0
        for _ in 0..<100 where stable < 5 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
            let now = (Theme.evaluations, focus.evaluations)
            stable = now == last ? stable + 1 : 0
            last = now
        }
    }
}

/// O mural das notas com o foco do teste no ambiente, como o mural usa o próprio.
private struct ThemeCanvasHost: View {
    let model: BoardModel
    let focus: FolderFocus
    let zoom: CanvasZoomController
    @Namespace private var namespace
    private let boardID = BoardID()

    var body: some View {
        BoardCanvasView(
            model: model, hero: HeroContext(namespace: namespace, isEnabled: false, presented: []), filter: nil, zoom: zoom,
            onOpen: { _ in }, boardID: boardID, generation: 0, inkTools: nil
        )
        .environment(focus)
    }
}
#endif
