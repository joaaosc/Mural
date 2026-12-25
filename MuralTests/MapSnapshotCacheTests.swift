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

    @Test("O cache tem teto em bytes de pixels, e o custo de cada mapa é o tamanho dele em RGBA")
    func hasAByteLimit() {
        #expect(key().byteCost == 300 * 2 * 140 * 2 * 4)
        #expect(MapSnapshotCache().byteLimit == MapSnapshotCache.defaultByteLimit)
        #expect(MapSnapshotCache(byteLimit: 1_000).byteLimit == 1_000)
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

    @Test("Falha não vai para o cache de imagens, mas vale por 60 s antes de perguntar de novo")
    func failureIsRememberedBriefly() async {
        var renders = 0
        let cache = MapSnapshotCache { _ in
            renders += 1
            return nil
        }
        #expect(await cache.image(for: key()) == nil)
        #expect(await cache.image(for: key()) == nil)
        #expect(renders == 1)
        #expect(await cache.image(for: key(), now: Date().addingTimeInterval(MapSnapshotCache.failureInterval + 1)) == nil)
        #expect(renders == 2)
    }

    @Test("O pino é desenhado em pontos: o mapa cobre a imagem inteira, nos quatro cantos, numa tela Retina")
    func pinKeepsTheMapOverTheWholeImage() throws {
        let map = NSImage(size: NSSize(width: 300, height: 140), flipped: false) { rect in
            NSColor(deviceRed: 0.2, green: 0.6, blue: 0.4, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let image = MapSnapshotCache.withPin(map, scale: 2)
        let rep = try #require(image.representations.first as? NSBitmapImageRep)
        #expect(image.size == NSSize(width: 300, height: 140))
        #expect(rep.pixelsWide == 600 && rep.pixelsHigh == 280)
        // O pino fica no centro: os cantos só têm o mapa.
        for (x, y) in [(4, 4), (595, 4), (4, 275), (595, 275)] {
            let pixel = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            #expect(pixel.alphaComponent > 0.99, "o canto \(x),\(y) deveria ser opaco")
            #expect(
                abs(pixel.redComponent - 0.2) < 0.02 && abs(pixel.greenComponent - 0.6) < 0.02 && abs(pixel.blueComponent - 0.4) < 0.02,
                "o canto \(x),\(y) deveria ter a cor do mapa")
        }
    }

    @Test("O pino é desenhado: perto do centro, acima da ponta, há pixels que não são da cor do mapa")
    func pinIsDrawnNearTheCenter() throws {
        let map = NSImage(size: NSSize(width: 300, height: 140), flipped: false) { rect in
            NSColor(deviceRed: 0.2, green: 0.6, blue: 0.4, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let image = MapSnapshotCache.withPin(map, scale: 2)
        let rep = try #require(image.representations.first as? NSBitmapImageRep)
        // A ponta do pino fica no centro e o corpo sobe dali; no bitmap (linha 0 no alto) isso são as linhas logo acima da do meio.
        // Uma faixa estreita e alta em volta da coluna central pega o corpo mesmo que um pixel isolado caísse no vão do desenho.
        var pinPixels = 0
        for y in (rep.pixelsHigh / 2 - 40)..<(rep.pixelsHigh / 2) {
            for x in (rep.pixelsWide / 2 - 6)...(rep.pixelsWide / 2 + 6) {
                let pixel = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                if abs(pixel.redComponent - 0.2) > 0.3 { pinPixels += 1 }
            }
        }
        #expect(pinPixels > 0, "sem o pino, o centro da imagem teria só a cor do mapa")
    }

    @Test("Cancelar o último que espera cancela o render e não conta como falha")
    func cancelStopsRender() async {
        var started = false
        var wasCancelled = false
        let cache = MapSnapshotCache { _ in
            started = true
            try? await Task.sleep(for: .seconds(10))
            wasCancelled = Task.isCancelled
            return nil
        }
        let waiting = Task { await cache.image(for: key()) }
        while !started { await Task.yield() }
        waiting.cancel()
        _ = await waiting.value
        #expect(wasCancelled)
        var retried = 0
        let again = MapSnapshotCache { _ in
            retried += 1
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        #expect(await again.image(for: key()) != nil)
        #expect(retried == 1)
    }

    @Test("Snapshot em RAM expira após 30 minutos e purgeAll limpa cache imediatamente")
    func ttlAndPurge() async {
        var renders = 0
        let cache = MapSnapshotCache(observeMemoryPressure: false) { _ in
            renders += 1
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        let target = key()
        let first = await cache.image(for: target)
        #expect(first != nil && renders == 1)
        #expect(cache.cachedImage(for: target, now: Date().addingTimeInterval(MapSnapshotCache.ttl - 10)) != nil)
        #expect(cache.cachedImage(for: target, now: Date().addingTimeInterval(MapSnapshotCache.ttl + 1)) == nil)

        _ = await cache.image(for: target)
        #expect(renders == 2)
        cache.purgeAll()
        #expect(cache.cachedImage(for: target) == nil)
    }
}
