import AppKit
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Cartão de lugar do Mapas")
@MainActor
struct MapPlaceCardTests {
    @Test("O mapa vai de borda a borda: a largura dele é a do cartão no mural")
    func mapWidthIsTheCardWidth() throws {
        let url = try #require(URL(string: "https://maps.apple.com/place?place-id=I123"))
        let item = BoardItem(
            kind: .appLink, title: "Almoço",
            appLink: AppLinkSnapshot(app: .maps, url: url, title: "Almoço", map: AppLinkMap(origin: .applePlaceID, placeID: "I123")),
            titleSetByUser: true)
        #expect(Double(MapPlaceCard.mapWidth) == BoardLayout.cardSize(for: item).width)
    }

    @Test("Cache de resolução em RAM expira após 30 minutos e purgeAll limpa as caixas")
    func resolutionCacheTTLAndPurge() {
        let cache = MapPlaceResolutionCache(observeMemoryPressure: false)
        let now = Date()
        let place = PlaceInfo(latitude: -23.55, longitude: -46.63, name: "Praça da Sé", address: "São Paulo, SP")
        let entry = ResolvedMapPlace(place: place, placeID: "I123", mapItem: nil, resolvedAt: now)
        cache.store(entry, forKey: "maps|I123")
        #expect(cache.cached(for: "maps|I123", now: now.addingTimeInterval(MapPlaceResolutionCache.ttl - 5))?.place == place)
        #expect(cache.cached(for: "maps|I123", now: now.addingTimeInterval(MapPlaceResolutionCache.ttl + 1)) == nil)

        cache.store(entry, forKey: "maps|I123")
        #expect(cache.box(for: "maps|I123").resolved != nil)
        cache.purgeAll()
        #expect(cache.box(for: "maps|I123").resolved == nil)
    }

    @Test("Quem está na tela perde o lugar vencido, e o descarte pede outra resolução")
    func expiredEntryLeavesTheBox() {
        let cache = MapPlaceResolutionCache(observeMemoryPressure: false)
        let now = Date()
        let place = PlaceInfo(latitude: 1, longitude: 2, name: "Café")
        cache.store(ResolvedMapPlace(place: place, placeID: nil, mapItem: nil, resolvedAt: now), forKey: "k")
        let box = cache.box(for: "k")
        cache.discardExpired(now: now.addingTimeInterval(60))
        #expect(box.resolved != nil && box.discards == 0)
        cache.discardExpired(now: now.addingTimeInterval(MapPlaceResolutionCache.ttl + 1))
        #expect(box.resolved == nil && box.discards == 1)
    }

    @Test("Atualizar no meio de uma consulta: a antiga não publica nem derruba a nova")
    func invalidateDuringResolve() async throws {
        let cache = MapPlaceResolutionCache(observeMemoryPressure: false)
        let url = try #require(URL(string: "https://maps.apple.com/place?place-id=I9"))
        let snapshot = AppLinkSnapshot(app: .maps, url: url, title: "Mapas", map: AppLinkMap(origin: .applePlaceID, placeID: "I9"))
        var answers: [CheckedContinuation<MapResolveResult, Never>] = []
        var resolver = MapLinkResolver()
        resolver.lookup = { _ in await withCheckedContinuation { answers.append($0) } }
        func found(_ name: String) -> MapResolveResult {
            .found(MapResolution(place: PlaceInfo(latitude: 1, longitude: 2, name: name)))
        }

        let old = Task { await cache.resolve(for: snapshot, remoteContentAllowed: true, resolver: resolver) }
        await waitUntil("a primeira consulta") { answers.count == 1 }
        cache.invalidate(for: snapshot)
        let new = Task { await cache.resolve(for: snapshot, remoteContentAllowed: true, resolver: resolver) }
        await waitUntil("a segunda consulta") { answers.count == 2 }
        answers[0].resume(returning: found("Antigo"))
        #expect(await old.value == nil)
        let joined = Task { await cache.resolve(for: snapshot, remoteContentAllowed: true, resolver: resolver) }
        for _ in 0..<20 { await Task.yield() }
        #expect(answers.count == 2, "quem chega depois divide a consulta nova")
        answers[1].resume(returning: found("Novo"))
        #expect(await new.value?.place.name == "Novo")
        #expect(await joined.value?.place.name == "Novo")
    }

    @Test("Revogar consentimento remoto expurga caches em RAM do MapKit")
    func consentBlockPurgesMapCaches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let consent = RemoteContentConsent(directory: root)
        let key = "maps|I-PURGE-\(UUID().uuidString)"
        let place = PlaceInfo(latitude: 10, longitude: 20, name: "Lugar")
        MapPlaceResolutionCache.shared.store(
            ResolvedMapPlace(place: place, placeID: "I-PURGE", mapItem: nil, resolvedAt: .now), forKey: key)
        let snapshotKey = MapSnapshotCache.Key(latitude: 10, longitude: 20, width: 240, height: 140, isDark: false)
        MapSnapshotCache.shared.setCachedImage(NSImage(size: NSSize(width: 1, height: 1)), for: snapshotKey)
        defer {
            MapPlaceResolutionCache.shared.purgeAll()
            MapSnapshotCache.shared.purgeAll()
        }

        consent.block(BoardID())
        #expect(MapPlaceResolutionCache.shared.cached(for: key) == nil)
        #expect(MapSnapshotCache.shared.cachedImage(for: snapshotKey) == nil)
    }

    @Test("PasteboardExporter sanitiza cartões legados do Mapas sem Place ID e preserva autoria")
    func pasteboardSanitizesLegacyMaps() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MapPasteboard-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = BoardModel(board: Board(), store: BoardStore(directory: root), persistence: .deferred)

        let legacyURL = try #require(URL(string: "https://maps.apple.com/place?coordinate=-23.55,-46.63&name=Cafe&address=Rua%20A"))
        let legacyItem = BoardItem(
            kind: .appLink, title: "Cafe",
            appLink: AppLinkSnapshot(
                app: .maps, url: legacyURL, title: "Cafe", subtitle: "Rua A",
                place: PlaceInfo(latitude: -23.55, longitude: -46.63, name: "Cafe", address: "Rua A")),
            titleSetByUser: false)
        PasteboardExporter.copy(legacyItem, from: model, to: pasteboard)
        #expect(pasteboard.string(forType: .URL) == "https://maps.apple.com/")
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")) == "Mapas")

        let placeIDItem = BoardItem(
            kind: .appLink, title: "Meu Ponto",
            appLink: AppLinkSnapshot(
                app: .maps, url: try #require(URL(string: "https://maps.apple.com/place?place-id=I777")), title: "Meu Ponto",
                map: AppLinkMap(origin: .applePlaceID, placeID: "I777")),
            titleSetByUser: true)
        PasteboardExporter.copy(placeIDItem, from: model, to: pasteboard)
        #expect(pasteboard.string(forType: .URL) == "https://maps.apple.com/place?place-id=I777")
        #expect(pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")) == "Meu Ponto")
    }

    @Test("Página de detalhe de Mapas não exibe botão Copiar Endereço nem dados MapKit quando bloqueada")
    func detailHasNoCopyAddressAndRespectsBlock() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = BoardModel(board: Board(), store: BoardStore(directory: root), persistence: .deferred)
        let cache = MapPlaceResolutionCache(observeMemoryPressure: false)
        let url = try #require(URL(string: "https://maps.apple.com/place?place-id=I555"))
        let snapshot = AppLinkSnapshot(
            app: .maps, url: url, title: "Mapas", map: AppLinkMap(origin: .applePlaceID, placeID: "I555"))
        cache.store(
            ResolvedMapPlace(
                place: PlaceInfo(latitude: -23.55, longitude: -46.63, name: "NomeMapKit", address: "EnderecoMapKit"),
                placeID: "I555", mapItem: nil, resolvedAt: .now),
            forKey: snapshot.dedupeKey)
        let item = BoardItem(kind: .appLink, title: "Mapas", appLink: snapshot, titleSetByUser: false)

        let host = NSHostingView(
            rootView: AppLinkDetailView(item: item, model: model, resolutions: cache)
                .environment(\.remoteContentAllowed, false))
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 700, height: 600),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let windowID = "maps-detail-\(UUID().uuidString)"
        window.setAccessibilityIdentifier(windowID)
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        await waitUntil("a página de Mapas montar", timeout: .seconds(5)) {
            host.layoutSubtreeIfNeeded()
            _ = ToolbarMenuAccessibilityTests.actionNames(window: windowID, ids: [])
            return accessibilityTexts(in: host).contains("Lugar no Mapas")
        }
        let texts = accessibilityTexts(in: host)
        #expect(texts.contains("Lugar no Mapas"))
        #expect(!texts.contains("Copiar Endereço"))
        #expect(!texts.contains("NomeMapKit"))
        #expect(!texts.contains("EnderecoMapKit"))
    }

    private func accessibilityTexts(in node: Any, depth: Int = 0) -> [String] {
        guard depth < 30, let object = node as? NSObject else { return [] }
        var texts: [String] = []
        for getter in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"] {
            let selector = NSSelectorFromString(getter)
            if object.responds(to: selector), let value = object.perform(selector)?.takeUnretainedValue() as? String {
                texts.append(value)
            }
        }
        let selector = NSSelectorFromString("accessibilityChildren")
        if object.responds(to: selector), let children = object.perform(selector)?.takeUnretainedValue() as? [Any] {
            texts += children.flatMap { accessibilityTexts(in: $0, depth: depth + 1) }
        }
        return texts
    }
}
