import AppKit
import ApplicationServices
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Atribuição no mural", .serialized)
@MainActor
struct ContentPresentationTests {
    @MainActor
    private final class Links {
        var opened: [URL] = []
        var cardOpened = false
    }

    enum Surface: String, CaseIterable {
        case preview = "Tempo"
        case button = "Tempo-cartao"
        case detail = "Tempo-detalhe"
    }

    private struct InteractiveWeather: View {
        let item: BoardItem
        let model: BoardModel
        var onOpen: () -> Void
        @Namespace private var namespace

        var body: some View {
            CardButton(item: item, model: model, hero: CardHero(namespace: namespace, isEnabled: false, isPresented: false), onOpen: onOpen)
        }
    }

    @Test("Com a marca carregada, a previsão identifica o serviço e abre a fonte correta", arguments: Surface.allCases, [false, true])
    func weather(surface: Surface, dark: Bool) async throws {
        let place = PlaceInfo(latitude: 1, longitude: 2, name: "Cidade Teste")
        let snapshot = AppLinkSnapshot(app: .weather, url: URL(string: "weather://")!, title: "Cidade Teste", place: place)
        let center = WeatherCenter(provider: FakeWeather(), loadImage: { _ in FakeWeather.fixturePNG })
        let data = try #require(await center.forecast(for: place))
        let links = Links()
        let item = BoardItem(kind: .appLink, title: snapshot.title, appLink: snapshot)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = BoardModel(board: Board(items: [item]), store: BoardStore(directory: root), persistence: .deferred)
        func card(allowed: Bool) -> some View {
            Group {
                switch surface {
                case .preview:
                    WeatherCard(snapshot: snapshot, title: snapshot.title, itemID: item.id, model: nil, center: center)
                case .button:
                    InteractiveWeather(item: item, model: model) { links.cardOpened = true }.environment(center)
                case .detail:
                    WeatherDetailAttribution(place: place, center: center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(dark ? Color.black : Color.white)
                }
            }
            .frame(width: 240, height: 160)
            .padding(20)
            .environment(\.remoteContentAllowed, allowed)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    links.opened.append(url)
                    return .handled
                })
        }
        let host = NSHostingView(rootView: card(allowed: true))
        let window = window(for: host, width: 280, height: 200, dark: dark)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        // Uma leitura inicial ativa a árvore de acessibilidade do SwiftUI no processo sem depender de `kAXWindowsAttribute`
        // devolver a janela quando outro app está em foco ou a máquina está sob carga.
        var bootstrap: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &bootstrap)

        let id = "weather-data-sources"
        func source() -> NSObject? {
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            return Self.accessibilityNode(withIdentifier: id, in: host)
        }
        await waitUntil("link das fontes (\(surface.rawValue), \(dark ? "escuro" : "claro"))", timeout: .seconds(10)) { source() != nil }
        try capture(host, name: surface.rawValue + (dark ? "-escuro" : "-claro"))
        let link = try #require(source())
        let pressed = Self.pressAccessibilityNode(link)
        #expect(pressed)
        await waitUntil("abrir as fontes", timeout: .seconds(5)) { !links.opened.isEmpty }
        #expect(links.opened == [data.attribution.legalURL])
        host.rootView = card(allowed: false)
        await waitUntil("revogar as fontes", timeout: .seconds(5)) { source() == nil && center.activeRenewalCount == 0 }
        #expect(center.cached(for: place) != nil)
        #expect(links.opened.count == 1 && !links.cardOpened)
    }

    @Test("O bloqueio vale para a imagem já carregada, para o cache e para as exportações")
    func mapSnapshot() async throws {
        let place = PlaceInfo(latitude: 11.2345, longitude: 22.3456, name: "Teste M01")
        let draft = try #require(
            AppLinkClassifier.classify(
                URL(string: "https://maps.apple.com/place?coordinate=11.2345,22.3456&name=Teste%20M01")!))
        let item = BoardItem(kind: .appLink, title: "M01", appLink: draft.snapshot)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = BoardModel(board: Board(items: [item]), store: BoardStore(directory: root), persistence: .deferred)
        let original = model.board
        func isRed(_ image: CGImage) throws -> Bool {
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let bitmap = try #require(
                CGContext(
                    data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try #require(bitmap.data?.assumingMemoryBound(to: UInt8.self))
            for y in stride(from: 0, to: image.height, by: 12) {
                for x in stride(from: 0, to: image.width, by: 12) {
                    let offset = y * bitmap.bytesPerRow + 4 * x
                    if bytes[offset] > 240 && bytes[offset + 1] < 15 && bytes[offset + 2] < 15 { return true }
                }
            }
            return false
        }
        func checkExports() async throws {
            let png = try #require(
                await BoardImageExporter.render(
                    board: original, model: model, linkPreviewFiles: nil, colorScheme: .light))
            let cover = try #require(
                await BoardCoverRenderer.render(
                    board: original, model: model, linkPreviewFiles: nil, palette: .neutral))
            #expect(try !isRed(png))
            #expect(try !isRed(cover))
            #expect(model.board == original)
        }
        try await checkExports()
        let drawing = NSImage(size: NSSize(width: 240, height: 140), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let data = try #require(drawing.tiffRepresentation)
        let marker = try #require(NSImage(data: data))
        let snapshots = MapSnapshotCache { _ in marker }
        let resolutions = MapPlaceResolutionCache(observeMemoryPressure: false)
        let keys = [1.0, 2.0].map {
            MapSnapshotCache.Key(latitude: place.latitude, longitude: place.longitude, width: 240, height: 140, isDark: false, scale: $0)
        }
        for key in keys { MapSnapshotCache.shared.setCachedImage(marker, for: key) }
        defer {
            for key in keys { MapSnapshotCache.shared.setCachedImage(nil, for: key) }
            resolutions.purgeAll()
        }
        func card(_ allowed: Bool) -> some View {
            MapPlaceCard(
                snapshot: draft.snapshot, title: item.title, itemID: item.id, model: nil,
                snapshots: snapshots, resolutions: resolutions
            )
            .environment(\.remoteContentAllowed, allowed)
            .environment(\.colorScheme, .light)
            .environment(\.displayScale, 2)
            .frame(width: 240, height: 300)
        }
        let host = NSHostingView(rootView: card(true))
        let window = window(for: host, width: 240, height: 300, dark: false)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        func containsMarker() throws -> Bool {
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            return try isRed(#require(rep.cgImage))
        }
        await waitUntil("exibir o mapa permitido", timeout: .seconds(3)) {
            (try? containsMarker()) == true
        }
        try capture(host, name: "Mapa-permitido")
        #expect(try containsMarker())
        host.rootView = card(false)
        try await Task.sleep(for: .milliseconds(180))
        try capture(host, name: "Mapa-bloqueado")
        #expect(try !containsMarker())
        #expect(snapshots.cachedImage(for: keys[1]) != nil)
        try await checkExports()
    }

    private actor Artwork: MusicArtworkFetching {
        private(set) var calls = 0
        func fetchArtwork(at url: URL) async throws -> Data {
            calls += 1
            return try await FixtureMusicArtworkFetcher().fetchArtwork(at: url)
        }
    }

    @Test("Uma capa da loja só inicia o download após a permissão do mural")
    func bookCover() async throws {
        let artwork = Artwork()
        let url = try #require(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/\(UUID())/100x100bb.jpg"))
        func cover(_ allowed: Bool) -> some View {
            LoadedBookCover(title: "B01", origin: .store(url), width: 120, artwork: artwork)
                .environment(\.remoteContentAllowed, allowed)
        }
        let host = NSHostingView(rootView: cover(false))
        let window = window(for: host, width: 180, height: 240, dark: false)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        #expect(await artwork.calls == 0)
        host.rootView = cover(true)
        await waitUntil("carregar a capa permitida") { BookCoverLoader.cached(url) != nil }
        host.rootView = cover(false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(await artwork.calls == 1)
    }

    @Test("Selo junto aos controles de reprodução", arguments: ["pt-BR", "de", "fr", "en", "es"])
    func badge(locale: String) async throws {
        let url = URL(string: "https://music.apple.com/us/album/test/1")!
        let music = MusicSnapshot(kind: .album, catalogID: "1", url: url, title: "Teste 01")
        let item = BoardItem(kind: .music, title: music.title, music: music)
        let content = MusicDetailContent(item: item, state: .needsAccess, phase: .idle, canPlay: true)
            .environment(\.locale, Locale(identifier: locale))
            .frame(width: 720, height: 480)
            .background(Color.white)
        let host = NSHostingView(rootView: content)
        let window = window(for: host, width: 720, height: 480, dark: false)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        try await Task.sleep(for: .milliseconds(120))
        try capture(host, name: "Selo-\(locale)")
    }

    private static func accessibilityNode(withIdentifier id: String, in root: NSView) -> NSObject? {
        var queue: [Any] = [root]
        while !queue.isEmpty {
            guard let node = queue.removeFirst() as? NSObject else { continue }
            if readAccessibility(node, "accessibilityIdentifier") as? String == id { return node }
            queue += readAccessibility(node, "accessibilityChildren") as? [Any] ?? []
        }
        return nil
    }

    /// Aciona `accessibilityPerformPress` no nó do SwiftUI (que não adota `NSAccessibilityProtocol` em Swift, como em `OffscreenForm`).
    private static func pressAccessibilityNode(_ node: NSObject) -> Bool {
        let selector = NSSelectorFromString("accessibilityPerformPress")
        guard node.responds(to: selector), let method = node.method(for: selector) else { return false }
        return unsafeBitCast(method, to: (@convention(c) (NSObject, Selector) -> Bool).self)(node, selector)
    }

    private static func readAccessibility(_ node: NSObject, _ getter: String) -> Any? {
        let selector = NSSelectorFromString(getter)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }

    private func window(for host: NSView, width: CGFloat, height: CGFloat, dark: Bool) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: -10000, y: -10000, width: width, height: height),
            styleMask: .borderless, backing: .buffered, defer: false)
        let id = UUID().uuidString
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.setAccessibilityIdentifier(id)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        return window
    }

    private func capture(_ host: NSView, name: String) throws {
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: name + ".png")
    }
}
