import Foundation
import Testing

@testable import Mural

@Suite("Cache da forma de onda: falhas lembradas, mural alheio e fila de leituras")
@MainActor
struct AudioWaveformCacheTests {
    @Test("Arquivo ilegível é lembrado como falha: não é lido de novo enquanto a data de modificação for a mesma")
    func failureIsRemembered() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("quebrado.m4a")
        try Data("isto não é áudio".utf8).write(to: url)
        let probe = WaveformLoadProbe(result: nil)
        let cache = AudioWaveformCache(load: { await probe.load($0) })

        #expect(await cache.peaks(for: url, isOwnBoard: true) == nil)
        #expect(await cache.peaks(for: url, isOwnBoard: true) == nil)
        #expect(await probe.count == 1)

        // O mesmo endereço com outra data (arquivo trocado) merece uma tentativa nova.
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: url.path)
        #expect(await cache.peaks(for: url, isOwnBoard: true) == nil)
        #expect(await probe.count == 2)
    }

    @Test("O registro de falhas tem teto: passando dele, as mais antigas são esquecidas e lidas de novo")
    func failuresAreCapped() async {
        let probe = WaveformLoadProbe(result: nil)
        let cache = AudioWaveformCache(load: { await probe.load($0) })
        let urls = (0...AudioWaveformCache.maximumFailures).map { URL(filePath: "/tmp/mural-falha-\($0).m4a") }
        for url in urls { _ = await cache.peaks(for: url, isOwnBoard: true) }
        #expect(cache.rememberedFailures == AudioWaveformCache.maximumFailures)
        #expect(await probe.count == urls.count)

        // A mais nova segue lembrada; a mais antiga foi esquecida.
        _ = await cache.peaks(for: urls[urls.count - 1], isOwnBoard: true)
        #expect(await probe.count == urls.count)
        _ = await cache.peaks(for: urls[0], isOwnBoard: true)
        #expect(await probe.count == urls.count + 1)
    }

    @Test("Leitura cancelada não vira falha: o cartão que voltar lê de novo")
    func cancelledReadIsNotAFailure() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("voz.m4a")
        try Data("x".utf8).write(to: url)
        let probe = WaveformLoadProbe(result: nil, isGated: true)
        let cache = AudioWaveformCache(load: { await probe.load($0) })

        let first = Task { await cache.peaks(for: url, isOwnBoard: true) }
        await probe.waitForStarted(1)
        first.cancel()
        await probe.release(count: 1)
        #expect(await first.value == nil)

        await probe.open()
        #expect(await cache.peaks(for: url, isOwnBoard: true) == nil)
        #expect(await probe.count == 2)
    }

    // MARK: Mural de outra pessoa

    @Test("Mural de outra pessoa: o arquivo não é lido nem guardado; no mural próprio é")
    func foreignBoardIsNeverRead() async {
        let probe = WaveformLoadProbe(result: [0.5])
        let cache = AudioWaveformCache(load: { await probe.load($0) })
        let url = URL(filePath: "/tmp/mural-alheio.m4a")

        #expect(await cache.peaks(for: url, isOwnBoard: false) == nil)
        #expect(cache.cachedPeaks(for: url, isOwnBoard: false) == nil)
        #expect(await probe.count == 0)

        #expect(await cache.peaks(for: url, isOwnBoard: true) == [0.5])
        #expect(await probe.count == 1)
        // O que está guardado serve ao mural próprio e a mais ninguém. O `NSCache` pode se esvaziar sob pressão de memória
        // (aconteceu em dois portões, com builds ao lado): a entrada sumir é do sistema, não deste cache. Mural alheio, nunca.
        withKnownIssue("NSCache esvaziado pelo sistema sob pressão de memória", isIntermittent: true) {
            #expect(cache.cachedPeaks(for: url, isOwnBoard: true) == [0.5])
        }
        #expect(cache.cachedPeaks(for: url, isOwnBoard: false) == nil)
    }

    // MARK: Fila de leituras

    @Test("No máximo duas leituras ao mesmo tempo: as outras esperam a vez e todas terminam")
    func readsAreBounded() async {
        let probe = WaveformLoadProbe(result: [0.5], isGated: true)
        let cache = AudioWaveformCache(load: { await probe.load($0) })
        let loads = (0..<5).map { index in
            Task { await cache.peaks(for: URL(filePath: "/tmp/mural-fila-\(index).m4a"), isOwnBoard: true) }
        }
        await probe.waitForStarted(AudioWaveformCache.maximumReads)
        // Tempo para as outras três (erradamente) começarem, se a fila não as segurasse.
        for _ in 0..<50 { await Task.yield() }
        #expect(await probe.active == 2)

        await probe.release(count: 2)
        await probe.waitForStarted(4)
        await probe.release(count: 2)
        await probe.waitForStarted(5)
        await probe.release(count: 1)
        for load in loads { #expect(await load.value == [0.5]) }
        #expect(await probe.peak == AudioWaveformCache.maximumReads)
    }

    @Test("Cartão que sai da tela esperando na fila não lê o arquivo nem ocupa vaga")
    func cancelledWaiterNeverReads() async {
        let probe = WaveformLoadProbe(result: [0.5], isGated: true)
        let cache = AudioWaveformCache(load: { await probe.load($0) })
        func url(_ index: Int) -> URL { URL(filePath: "/tmp/mural-espera-\(index).m4a") }
        let running = (0..<2).map { index in Task { await cache.peaks(for: url(index), isOwnBoard: true) } }
        await probe.waitForStarted(2)
        let waiting = Task { await cache.peaks(for: url(2), isOwnBoard: true) }
        for _ in 0..<50 { await Task.yield() }

        waiting.cancel()
        // Libera tudo de uma vez: se a cancelada tivesse furado a fila, ela estaria presa na leitura e o teste falharia sem travar.
        await probe.open()
        #expect(await waiting.value == nil)
        for load in running { _ = await load.value }
        #expect(await probe.count == 2)

        // A vaga voltou inteira: o pedido seguinte lê normalmente.
        #expect(await cache.peaks(for: url(3), isOwnBoard: true) == [0.5])
        #expect(await probe.count == 3)
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralTests-WaveformCache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

/// O cálculo da forma de onda trocado por uma versão que conta as chamadas e, se `isGated`, espera o teste liberar cada uma.
private actor WaveformLoadProbe {
    let result: [Float]?
    private var isGated: Bool
    private(set) var count = 0
    private(set) var active = 0
    private(set) var peak = 0
    private var startWaiters: [(expected: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var releases: [CheckedContinuation<Void, Never>] = []

    init(result: [Float]?, isGated: Bool = false) {
        self.result = result
        self.isGated = isGated
    }

    func load(_: URL) async -> [Float]? {
        count += 1
        active += 1
        peak = max(peak, active)
        let ready = startWaiters.filter { count >= $0.expected }
        startWaiters.removeAll { count >= $0.expected }
        for waiter in ready { waiter.continuation.resume() }
        if isGated { await withCheckedContinuation { releases.append($0) } }
        active -= 1
        return result
    }

    func waitForStarted(_ expected: Int) async {
        guard count < expected else { return }
        await withCheckedContinuation { startWaiters.append((expected, $0)) }
    }

    func release(count amount: Int) {
        let released = releases.prefix(amount)
        releases.removeFirst(released.count)
        for continuation in released { continuation.resume() }
    }

    /// Deixa de esperar: as leituras seguintes passam direto, e as que esperam são liberadas.
    func open() {
        isGated = false
        release(count: releases.count)
    }
}
