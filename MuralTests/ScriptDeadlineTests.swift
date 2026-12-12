import Testing

@testable import Mural

/// O prazo externo das chamadas de script do WebKit (`callJavaScript` não tem tempo-limite): uma página travada não prende ninguém.
@Suite("Prazo das chamadas de script")
@MainActor
struct ScriptDeadlineTests {
    @Test("Cancelar a leitura libera o prazo e cancela o trabalho em curso")
    func cancellationCutsDeadline() async {
        var started = false
        let task = Task {
            await runWithDeadline(.seconds(10)) {
                started = true
                do { try await Task.sleep(for: .seconds(20)) } catch { return 1 }
                return 2
            }
        }
        while !started { await Task.yield() }
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        #expect(await task.value == nil)
        #expect(clock.now - start < .seconds(2))
    }

    @Test("Trabalho que não volta devolve nil no prazo; trabalho rápido devolve o resultado")
    func deadlineCutsStuckWork() async {
        let clock = ContinuousClock()
        let started = clock.now
        // Dorme 30 s: se o prazo não valesse, o teste passaria de 5 s.
        let stuck: Int? = await runWithDeadline(.milliseconds(100)) {
            try? await Task.sleep(for: .seconds(30))
            return 1
        }
        #expect(stuck == nil)
        #expect(clock.now - started < .seconds(5))
        let quick: Int? = await runWithDeadline(.seconds(5)) { 7 }
        #expect(quick == 7)
    }
}
