import Foundation
import Testing

@testable import Mural

@Suite("Cache da forma de onda: falhas lembradas")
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

        #expect(await cache.peaks(for: url) == nil)
        #expect(await cache.peaks(for: url) == nil)
        #expect(await probe.count == 1)

        // O mesmo endereço com outra data (arquivo trocado) merece uma tentativa nova.
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: url.path)
        #expect(await cache.peaks(for: url) == nil)
        #expect(await probe.count == 2)
    }

    @Test("O registro de falhas tem teto: passando dele, as mais antigas são esquecidas e lidas de novo")
    func failuresAreCapped() async {
        let probe = WaveformLoadProbe(result: nil)
        let cache = AudioWaveformCache(load: { await probe.load($0) })
        let urls = (0...AudioWaveformCache.maximumFailures).map { URL(filePath: "/tmp/mural-falha-\($0).m4a") }
        for url in urls { _ = await cache.peaks(for: url) }
        #expect(cache.rememberedFailures == AudioWaveformCache.maximumFailures)
        #expect(await probe.count == urls.count)

        // A mais nova segue lembrada; a mais antiga foi esquecida.
        _ = await cache.peaks(for: urls[urls.count - 1])
        #expect(await probe.count == urls.count)
        _ = await cache.peaks(for: urls[0])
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

        let first = Task { await cache.peaks(for: url) }
        await probe.waitForStarted(1)
        first.cancel()
        await probe.release(count: 1)
        #expect(await first.value == nil)

        await probe.open()
        #expect(await cache.peaks(for: url) == nil)
        #expect(await probe.count == 2)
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
