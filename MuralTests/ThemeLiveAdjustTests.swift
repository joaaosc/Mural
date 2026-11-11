import Foundation
import Testing

@testable import Mural

/// O ajuste ao vivo do tema próprio: o app só recebe a receita quando o ponteiro para, a gravação sai ao soltar e as
/// capas (a marca) só mudam depois de uma pausa maior. Os prazos são curtos aqui; os testes esperam pela CONDIÇÃO.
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

    @Test("Uma rajada de mudanças chega ao app uma vez só, depois da pausa, e só a última vale")
    func burstAppliesOnce() async {
        let (store, _) = makeStore()
        let applications = count { store.customRecipe }
        for hue in stride(from: 10.0, through: 100, by: 10) { store.scheduleCustomRecipe(recipe(hue), isAdjusting: true) }
        #expect(store.customRecipe == .customDefault, "nada chega ao app enquanto as mudanças não param")
        #expect(await wait { store.customRecipe == recipe(100) })
        #expect(applications.value == 1)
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
}
