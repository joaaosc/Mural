import Testing

@testable import Mural

/// O prazo externo das chamadas de script do WebKit (`callJavaScript` não tem tempo-limite): uma página travada não prende ninguém.
@Suite("Prazo das chamadas de script")
@MainActor
struct ScriptDeadlineTests {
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
