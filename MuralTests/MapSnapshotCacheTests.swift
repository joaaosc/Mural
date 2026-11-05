import AppKit
import Foundation
import Testing

@testable import Mural

@Suite("Cache de imagens de mapa")
@MainActor
struct MapSnapshotCacheTests {
    private func key(dark: Bool = false, latitude: Double = -23.5505) -> MapSnapshotCache.Key {
        .init(latitude: latitude, longitude: -46.6333, width: 300, height: 140, isDark: dark)
    }

    @Test("A mesma chave, pedida junto, renderiza uma vez só e depois vem do cache")
    func coalesces() async {
        var renders = 0
        let cache = MapSnapshotCache { _ in
            renders += 1
            try? await Task.sleep(for: .milliseconds(30))
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        async let first = cache.image(for: key())
        async let second = cache.image(for: key())
        let (a, b) = await (first, second)
        #expect(a != nil && a === b)
        #expect(await cache.image(for: key()) === a)
        #expect(renders == 1)
    }

    @Test("Aparência e coordenadas diferentes são chaves diferentes; arredondamento a 0,0001 junta as próximas")
    func keys() {
        #expect(key(dark: false) != key(dark: true))
        #expect(key(latitude: -23.55051) == key(latitude: -23.55049))
        #expect(key(latitude: -23.5505) != key(latitude: -23.5515))
    }

    @Test("No máximo dois renders ao mesmo tempo")
    func limitsConcurrency() async {
        var running = 0
        var peak = 0
        let cache = MapSnapshotCache(maxConcurrent: 2) { _ in
            running += 1
            peak = max(peak, running)
            try? await Task.sleep(for: .milliseconds(30))
            running -= 1
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        let tasks = (0..<6).map { index in
            let key = key(latitude: Double(index))
            return Task { await cache.image(for: key) }
        }
        for task in tasks { _ = await task.value }
        #expect(peak == 2)
    }

    @Test("Falha do render não vai para o cache")
    func failureNotCached() async {
        var renders = 0
        let cache = MapSnapshotCache { _ in
            renders += 1
            return nil
        }
        #expect(await cache.image(for: key()) == nil)
        #expect(await cache.image(for: key()) == nil)
        #expect(renders == 2)
    }
}
