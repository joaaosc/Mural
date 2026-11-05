import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de app: rótulo e valor")
@MainActor
struct AppLinkCardTests {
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

    @Test("Mapas: o valor traz o endereço")
    func maps() throws {
        let item = try item("https://maps.apple.com/place?coordinate=-23.5505,-46.6333&name=Centro&address=S%C3%A3o%20Paulo")
        #expect(item.title == "Centro")
        #expect(CardAccessibilityValue.text(for: item) == "Mapas, São Paulo")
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
