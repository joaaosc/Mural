import AppKit
import Foundation
import MuralKit
import SwiftUI
import Synchronization
import Testing

@testable import Mural

@Suite("Cartão de app: rótulo e valor")
@MainActor
struct AppLinkCardTests {
    @Test("Rodar ocupa o rodapé de 26 pt e mantém alvo mínimo de 20 pt no mural afastado")
    func shortcutRunSize() {
        #expect(AppLinkCard.runButtonSide == 26)
        #expect(AppLinkCard.runButtonScale(zoom: 1) == 1)
        #expect(AppLinkCard.runButtonSide * AppLinkCard.runButtonScale(zoom: 0.4) * 0.4 == 20)
    }

    @Test("Cartão e detalhe do Tempo bloqueados ignoram o cache e não baixam a marca", arguments: [false, true])
    func blockedWeatherIgnoresCache(cached: Bool) async throws {
        let downloads = Mutex(0)
        let cacheClockReads = Mutex(0)
        let provider = FakeWeather()
        let center = WeatherCenter(
            provider: provider,
            now: {
                cacheClockReads.withLock { $0 += 1 }
                return .now
            },
            loadImage: { _ in
                downloads.withLock { $0 += 1 }
                return FakeWeather.fixturePNG
            })
        let place = PlaceInfo(latitude: -23.55, longitude: -46.63, name: "São Paulo")
        let data = cached ? await center.forecast(for: place) : nil
        if cached { _ = try #require(data) }
        let clockReadsBeforeMount = cacheClockReads.withLock { $0 }
        let downloadsBeforeMount = downloads.withLock { $0 }
        let snapshot = AppLinkSnapshot(app: .weather, url: URL(string: "weather://")!, title: "São Paulo", place: place)
        let item = BoardItem(kind: .appLink, title: "São Paulo", appLink: snapshot)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(), store: BoardStore(directory: directory), persistence: .deferred)
        let host = NSHostingView(
            rootView: AppLinkDetailView(item: item, model: model, center: center)
                .environment(\.remoteContentAllowed, false)
                .environment(\.colorScheme, .light))
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 900, height: 700),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let windowID = "weather-detail-\(UUID().uuidString)"
        window.setAccessibilityIdentifier(windowID)
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        await waitUntil("a página do Tempo montar", timeout: .seconds(5)) {
            host.layoutSubtreeIfNeeded()
            _ = ToolbarMenuAccessibilityTests.actionNames(window: windowID, ids: [])
            return accessibilityTexts(in: host).contains("São Paulo")
        }
        let texts = accessibilityTexts(in: host)
        #expect(texts.contains("São Paulo"), "a página está montada antes de conferir a atribuição")
        #expect(!texts.contains("Apple Weather"))
        #expect(!texts.contains("Fontes de dados"))

        let card = NSHostingView(
            rootView: WeatherCard(snapshot: snapshot, title: item.title, itemID: item.id, model: nil, center: center)
                .environment(\.remoteContentAllowed, false)
                .frame(width: 240, height: 160))
        window.contentView = card
        let blocked = WeatherFormat.spoken(.blocked, city: item.title)
        await waitUntil("o cartão do Tempo anunciar a previsão bloqueada", timeout: .seconds(5)) {
            card.layoutSubtreeIfNeeded()
            _ = ToolbarMenuAccessibilityTests.actionNames(window: windowID, ids: [])
            return accessibilityTexts(in: card).contains(blocked)
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!accessibilityTexts(in: card).contains("Fontes de dados"))
        #expect(cacheClockReads.withLock { $0 } == clockReadsBeforeMount)
        #expect(await provider.calls == (cached ? 1 : 0))
        #expect(downloads.withLock { $0 } == downloadsBeforeMount)
        if let data {
            _ = await center.mark(at: data.attribution.markLightURL)
            #expect(downloads.withLock { $0 } == downloadsBeforeMount + 1, "o carregador injetado está ativo")
        }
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

    private func item(_ text: String, title: String? = nil) throws -> BoardItem {
        let url = try #require(URL(string: text))
        let snapshot = try #require(AppLinkClassifier.classify(url, title: title)).snapshot
        return BoardItem(kind: .appLink, title: snapshot.displayName, appLink: snapshot)
    }

    @Test("Notas: o título é o rótulo e o valor diz o app")
    func notes() throws {
        let item = try item("applenotes://showNote?identifier=ABC", title: "Lista de compras")
        #expect(item.title == "Lista de compras")
        #expect(CardAccessibilityValue.text(for: item) == "Notas")
    }

    @Test("Mapas: não expõe endereço sem mapa visível e só usa título autoral no rótulo")
    func maps() throws {
        let authored = try item("https://maps.apple.com/place?coordinate=-23.5505,-46.6333&name=Centro&address=S%C3%A3o%20Paulo")
        #expect(authored.title == "Centro")
        #expect(CardAccessibilityValue.text(for: authored) == "Mapas")

        let placeIDItem = BoardItem(
            kind: .appLink, title: "Restaurante",
            appLink: AppLinkSnapshot(
                app: .maps, url: try #require(URL(string: "https://maps.apple.com/place?place-id=I123")), title: "Restaurante",
                map: AppLinkMap(origin: .applePlaceID, placeID: "I123")),
            titleSetByUser: false)
        #expect(CardAccessibilityValue.label(for: placeIDItem) == "Lugar no Mapas")

        var renamed = placeIDItem
        renamed.title = "Almoço dia 2"
        renamed.titleSetByUser = true
        #expect(CardAccessibilityValue.label(for: renamed) == "Almoço dia 2")
    }

    @Test("Atalhos: o valor diz o app")
    func shortcuts() throws {
        let item = try item("shortcuts://run-shortcut?name=Resumo")
        #expect(item.title == "Resumo")
        #expect(CardAccessibilityValue.text(for: item) == "Atalhos")
    }

    private func calendarItem(allDay: Bool) throws -> BoardItem {
        let start = Calendar(identifier: .gregorian).date(
            from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 11, day: 6, hour: 14))!
        let event = EventInfo(
            identifier: "ev", start: start, end: start.addingTimeInterval(5_400), isAllDay: allDay, location: "Sala 3")
        let url = try #require(URL(string: "ical://ekevent/20261106/ev"))
        let snapshot = AppLinkSnapshot(app: .calendar, url: url, title: "Reunião", event: event)
        return BoardItem(kind: .appLink, title: "Reunião", appLink: snapshot)
    }

    @Test("Calendário: o valor traz data, hora e local")
    func calendarValue() throws {
        let value = CardAccessibilityValue.text(
            for: try calendarItem(allDay: false), locale: Locale(identifier: "pt_BR"), timeZone: TimeZone(identifier: "UTC")!)
        #expect(value == "Evento do Calendário, sexta-feira, 6 de novembro, 14:00 – 15:30, Sala 3")
    }

    @Test("Calendário: dia inteiro")
    func calendarAllDay() throws {
        let value = CardAccessibilityValue.text(
            for: try calendarItem(allDay: true), locale: Locale(identifier: "pt_BR"), timeZone: TimeZone(identifier: "UTC")!)
        #expect(value.contains("Dia inteiro"))
    }

    private var forecast: WeatherCardData {
        WeatherCardData(
            condition: "Parcialmente nublado", kind: .clear, symbolName: "cloud.sun.fill",
            temperature: Measurement(value: 23, unit: .celsius), high: Measurement(value: 27, unit: .celsius),
            low: Measurement(value: 18, unit: .celsius), isDaylight: true,
            attribution: WeatherAttributionData(
                markLightURL: URL(string: "https://example.invalid/l")!, markDarkURL: URL(string: "https://example.invalid/d")!,
                legalURL: URL(string: "https://example.invalid/legal")!, serviceName: "Apple Weather"),
            expires: .distantFuture)
    }

    @Test("Tempo: previsão falada e indisponível")
    func weather() {
        #expect(
            WeatherFormat.spoken(forecast, city: "São Paulo", fahrenheit: false)
                == "Previsão do tempo em São Paulo: 23 graus, parcialmente nublado, máxima 27, mínima 18")
        #expect(WeatherFormat.unavailable(city: "São Paulo").hasSuffix("indisponível"))
        #expect(WeatherFormat.degrees(forecast.temperature, fahrenheit: true) == "73°")
    }
}
