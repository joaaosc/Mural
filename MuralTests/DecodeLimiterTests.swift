import Testing

@testable import Mural

@Suite("Fila de decodificações")
struct DecodeLimiterTests {
    @Test("Quem passa do limite espera, e a vaga liberada vai para o primeiro da fila")
    func waitersGoInOrder() async {
        let limiter = DecodeLimiter(limit: 2)
        #expect(await limiter.acquire())
        #expect(await limiter.acquire())

        let third = Task { await limiter.acquire() }
        while await limiter.waiting < 1 { await Task.yield() }
        let fourth = Task { await limiter.acquire() }
        while await limiter.waiting < 2 { await Task.yield() }

        await limiter.release()
        #expect(await third.value)
        #expect(await limiter.waiting == 1)
        await limiter.release()
        #expect(await fourth.value)
        #expect(await limiter.waiting == 0)
    }

    @Test("Quem espera e é cancelado sai da fila sem levar a vaga")
    func cancelledWaiterLeavesTheQueue() async {
        let limiter = DecodeLimiter(limit: 1)
        #expect(await limiter.acquire())
        let waiting = Task { await limiter.acquire() }
        while await limiter.waiting < 1 { await Task.yield() }

        waiting.cancel()
        #expect(await waiting.value == false)
        #expect(await limiter.waiting == 0)
        await limiter.release()
        #expect(await limiter.acquire())
    }

    @Test("Espera cancelada no instante em que a vaga é liberada devolve a vaga a quem vem depois")
    func cancelledWaiterHandsTheSlotOn() async {
        // O cancelamento e a liberação correm em paralelo; repetir cobre as duas ordens possíveis.
        for _ in 0..<50 {
            let limiter = DecodeLimiter(limit: 1)
            _ = await limiter.acquire()
            let cancelled = Task { await limiter.acquire() }
            let next = Task { await limiter.acquire() }
            while await limiter.waiting < 2 { await Task.yield() }

            cancelled.cancel()
            await limiter.release()
            _ = await cancelled.value
            // A vaga não pode ficar parada com `next` na fila: ou foi direto para ele, ou a espera cancelada a devolveu.
            let stranded = await limiter.waiting
            next.cancel()
            _ = await next.value
            #expect(stranded == 0)
        }
    }
}
