import Foundation
import Testing

@testable import Mural

/// O ajuste ao vivo do tema próprio: o app recebe a receita enquanto o ponteiro arrasta, num ritmo limitado, a gravação sai
/// ao soltar e as capas (a marca) só mudam depois de uma pausa maior. Os prazos são curtos aqui; os testes esperam pela
/// CONDIÇÃO.
@Suite("Ajuste ao vivo do tema próprio")
@MainActor
struct ThemeLiveAdjustTests {
    private func makeStore(coverDelay: Duration = .milliseconds(150)) -> (ThemeStore, UserDefaults) {
        let name = "ThemeLiveAdjustTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (ThemeStore(preferences: defaults, applyDelay: .milliseconds(40), coverDelay: coverDelay), defaults)
    }

    /// Espera até `condition` valer, no máximo 20 s (a máquina pode estar ocupada).
    private func wait(until condition: () -> Bool) async -> Bool {
        for _ in 0..<2000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    /// Conta quantas vezes a Observação avisou, rearmando-a a cada aviso; a classe existe porque o `onChange` é `@Sendable`.
    private final class Counter: @unchecked Sendable {
        var value = 0
        let read: @MainActor () -> Void

        init(read: @escaping @MainActor () -> Void) {
            self.read = read
            MainActor.assumeIsolated { arm() }
        }

        @MainActor private func arm() {
            withObservationTracking {
                read()
            } onChange: {
                MainActor.assumeIsolated {
                    self.value += 1
                    self.arm()
                }
            }
        }
    }

    private func count<T>(_ read: @escaping @MainActor () -> T) -> Counter { Counter { _ = read() } }

    private func recipe(_ hue: Double) -> PaletteRecipe { PaletteRecipe(hue: hue, saturation: 0.4, depth: 0.2) }

    @Test("Numa rajada de mudanças a primeira chega ao app na hora e, das outras, só a última, ao fim do intervalo")
    func burstAppliesTheFirstNowAndTheLastAfterTheInterval() async {
        let (store, defaults) = makeStore()
        let applications = count { store.customRecipe }
        for hue in stride(from: 10.0, through: 100, by: 10) { store.scheduleCustomRecipe(recipe(hue), isAdjusting: true) }
        #expect(store.customRecipe == recipe(10), "a primeira mudança do arrasto chega ao app na hora")
        #expect(applications.value == 1, "as que chegam dentro do intervalo esperam")
        #expect(await wait { store.customRecipe == recipe(100) })
        #expect(applications.value == 2, "das que esperavam, só a última foi aplicada")
        #expect(defaults.object(forKey: ThemeStore.customRecipeKey) == nil, "arrastando não grava")
    }

    @Test("Um arrasto contínuo chega ao app no máximo uma vez por intervalo")
    func continuousDragIsRateLimited() async {
        let (store, _) = makeStore()
        let applications = count { store.customRecipe }
        let clock = ContinuousClock()
        let start = clock.now
        // Uma mudança a cada 2 ms por uns 240 ms: sem limite seriam mais de cem aplicações.
        for step in 1...120 {
            store.scheduleCustomRecipe(recipe(Double(step)), isAdjusting: true)
            try? await Task.sleep(for: .milliseconds(2))
        }
        let intervals = Int((clock.now - start) / .milliseconds(40))
        #expect(applications.value >= 2, "o app acompanha o arrasto, e não só o fim dele")
        #expect(applications.value <= intervals + 1, "\(applications.value) aplicações em \(intervals) intervalos")
        #expect(await wait { store.customRecipe == recipe(120) }, "a última mudança sempre chega")
    }

    @Test("Mudança sem ponteiro grava quando para; com o ponteiro arrastando, só mostra")
    func pointerlessChangePersistsAfterPause() async {
        let (store, defaults) = makeStore()
        store.scheduleCustomRecipe(recipe(50), isAdjusting: true)
        #expect(await wait { store.customRecipe == recipe(50) })
        #expect(defaults.object(forKey: ThemeStore.customRecipeKey) == nil, "arrastando não grava")

        store.scheduleCustomRecipe(recipe(60), isAdjusting: false)
        #expect(await wait { defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [60, 0.4, 0.2] })
    }

    @Test("Soltar aplica e grava na hora, e a marca da capa só muda depois da pausa, uma vez")
    func releasePersistsNowAndCoverMarkLater() async {
        let (store, defaults) = makeStore()
        let first = store.customCoverMark
        let markChanges = count { store.customCoverMark }
        store.finishCustomRecipe(recipe(70))
        store.finishCustomRecipe(recipe(80))
        #expect(store.customRecipe == recipe(80))
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [80, 0.4, 0.2])
        #expect(store.customCoverMark == first, "as capas esperam a pausa")
        #expect(await wait { store.customCoverMark == recipe(80).coverMark })
        #expect(markChanges.value == 1)
    }

    @Test("Fechar o editor grava e atualiza a marca da capa na hora")
    func closingFlushesTheCoverMark() {
        let (store, defaults) = makeStore(coverDelay: .seconds(60))
        store.finishCustomRecipe(recipe(90))
        #expect(store.customCoverMark != recipe(90).coverMark)
        store.flushCustomCoverMark()
        #expect(store.customCoverMark == recipe(90).coverMark)
        #expect(ThemeStore(preferences: defaults).customRecipe == recipe(90))
    }

    @Test("Receita igual à gravada não escreve nas preferências nem muda a marca")
    func unchangedRecipeIsNotWritten() {
        let (store, defaults) = makeStore()
        store.finishCustomRecipe(.customDefault)
        store.flushCustomCoverMark()
        #expect(defaults.object(forKey: ThemeStore.customRecipeKey) == nil)
        #expect(store.customCoverMark == PaletteRecipe.customDefault.coverMark)
    }

    @Test("Soltar cancela a espera de um ajuste em curso, e a receita final é a do soltar")
    func releaseCancelsPendingAdjustment() async {
        let (store, defaults) = makeStore()
        store.scheduleCustomRecipe(recipe(50), isAdjusting: true)
        store.finishCustomRecipe(recipe(60))
        #expect(store.customRecipe == recipe(60))
        // Dá tempo de sobra para a espera cancelada (40 ms) disparar, se não tivesse sido cancelada.
        try? await Task.sleep(for: .milliseconds(300))
        #expect(store.customRecipe == recipe(60), "a prévia antiga não volta por cima do soltar")
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [60, 0.4, 0.2])
    }

    @Test("Trocar de paleta com uma aplicação pendente não perde a receita nem muda a paleta")
    func paletteChangeKeepsPendingApplication() async {
        let (store, defaults) = makeStore()
        store.scheduleCustomRecipe(recipe(30), isAdjusting: false)
        store.defaultPalette = .rose
        #expect(await wait { defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [30, 0.4, 0.2] })
        #expect(store.customRecipe == recipe(30))
        #expect(store.palette == .rose)
        #expect(defaults.string(forKey: ThemeStore.key) == ThemePalette.rose.rawValue)
    }

    @Test("commitCustomRecipe cancela o ajuste que ainda esperava: a receita dele não volta por cima")
    func commitCancelsThePendingAdjustment() async {
        let (store, defaults) = makeStore()
        store.scheduleCustomRecipe(recipe(50), isAdjusting: true)
        store.scheduleCustomRecipe(recipe(55), isAdjusting: false)
        store.commitCustomRecipe(recipe(120))
        // Tempo de sobra para o intervalo (40 ms) e a pausa da gravação sem ponteiro (120 ms) dispararem, se não cancelados.
        try? await Task.sleep(for: .milliseconds(400))
        #expect(store.customRecipe == recipe(120))
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [120, 0.4, 0.2])
    }

    @Test("Ao encerrar, a receita que esperava o intervalo é aplicada e gravada")
    func terminationPersistsTheWaitingRecipe() {
        let (store, defaults) = makeStore()
        store.scheduleCustomRecipe(recipe(50), isAdjusting: true)
        store.scheduleCustomRecipe(recipe(70), isAdjusting: true)
        store.persistPendingAdjustment()
        #expect(store.customRecipe == recipe(70))
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [70, 0.4, 0.2])
    }

    @Test("Ao encerrar, o arrasto em curso e o ajuste sem ponteiro ainda não gravado são gravados")
    func terminationPersistsWhatWasOnlyShown() {
        let (dragging, draggingDefaults) = makeStore()
        dragging.scheduleCustomRecipe(recipe(50), isAdjusting: true)
        dragging.persistPendingAdjustment()
        #expect(draggingDefaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [50, 0.4, 0.2])

        let (keyboard, keyboardDefaults) = makeStore()
        keyboard.scheduleCustomRecipe(recipe(60), isAdjusting: false)
        #expect(keyboardDefaults.object(forKey: ThemeStore.customRecipeKey) == nil, "sem ponteiro, grava só depois da pausa")
        keyboard.persistPendingAdjustment()
        #expect(keyboardDefaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [60, 0.4, 0.2])
    }

    @Test("commitCustomRecipe grava e atualiza a marca da capa na hora")
    func commitUpdatesTheMarkImmediately() {
        let (store, defaults) = makeStore(coverDelay: .seconds(60))
        store.commitCustomRecipe(recipe(120))
        #expect(store.customCoverMark == recipe(120).coverMark)
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [120, 0.4, 0.2])
    }

    // MARK: Dois editores abertos

    @Test("Editor que ninguém mexeu não grava ao fechar, e o que mexeu ou está arrastando, sim")
    func closingOnlyCommitsWhenTouched() {
        var idle = CustomThemeDraftTracker()
        #expect(!idle.shouldCommitOnClose(isAdjusting: false))
        #expect(idle.shouldCommitOnClose(isAdjusting: true))
        let scheduled = idle.draftChanged(recipe(10))
        #expect(scheduled)
        #expect(idle.shouldCommitOnClose(isAdjusting: false))
    }

    @Test("Editor parado acompanha a receita nova do app, sem agendá-la de volta")
    func idleEditorFollowsTheStore() {
        var tracker = CustomThemeDraftTracker()
        let adopted = tracker.storeChanged(to: recipe(200), draft: recipe(10))
        #expect(adopted == recipe(200))
        let scheduled = tracker.draftChanged(recipe(200))
        #expect(!scheduled, "a mudança vinda do app não volta para o app")
        #expect(!tracker.shouldCommitOnClose(isAdjusting: false))
        let again = tracker.storeChanged(to: recipe(200), draft: recipe(200))
        #expect(again == nil)
    }

    @Test("Editor que a pessoa mexeu não troca o rascunho pela receita de fora")
    func editedEditorKeepsItsDraft() {
        var tracker = CustomThemeDraftTracker()
        let scheduled = tracker.draftChanged(recipe(40))
        #expect(scheduled)
        let adopted = tracker.storeChanged(to: recipe(200), draft: recipe(40))
        #expect(adopted == nil)
    }

    @Test("Editor que já entregou o rascunho volta a acompanhar o app e não regrava ao fechar")
    func deliveredEditorFollowsAgain() {
        var tracker = CustomThemeDraftTracker()
        let scheduled = tracker.draftChanged(recipe(40))
        #expect(scheduled)
        let echo = tracker.storeChanged(to: recipe(40), draft: recipe(40))
        #expect(echo == nil, "o app recebeu o rascunho deste editor: nada a adotar")
        #expect(!tracker.shouldCommitOnClose(isAdjusting: false), "o rascunho já foi entregue")
        let adopted = tracker.storeChanged(to: recipe(200), draft: recipe(40))
        #expect(adopted == recipe(200), "outro editor mudou a receita depois: este acompanha")
    }

    @Test("Fechar o editor parado depois de outro mudar a receita deixa a receita nova")
    func staleEditorDoesNotOverwrite() {
        let (store, defaults) = makeStore()
        let stale = CustomThemeDraftTracker()
        store.commitCustomRecipe(recipe(150))
        if stale.shouldCommitOnClose(isAdjusting: false) { store.finishCustomRecipe(recipe(0)) }
        store.flushCustomCoverMark()
        #expect(store.customRecipe == recipe(150))
        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [150, 0.4, 0.2])
    }
}
