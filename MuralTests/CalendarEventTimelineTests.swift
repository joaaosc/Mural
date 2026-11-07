import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartão de evento: linha do tempo e textos dos desenhos")
@MainActor
struct CalendarEventTimelineTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let portuguese = Locale(identifier: "pt_BR")

    /// O instante `hora:minuto` do dia `day` de novembro de 2026 no fuso pedido.
    private func date(_ hour: Int, _ minute: Int = 0, day: Int = 6, in zone: TimeZone? = nil) -> Date {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(timeZone: zone ?? utc, year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func event(from start: Date, to end: Date, allDay: Bool = false) -> EventInfo {
        EventInfo(identifier: "ev", start: start, end: end, isAllDay: allDay)
    }

    @Test("Uma hora de evento: uma hora de folga antes e outra depois, em 3 linhas")
    func oneHour() {
        let window = CalendarEventTimeline(start: date(20), end: date(21), timeZone: utc)
        #expect(window.start == date(19))
        #expect(window.rows == 3)
        #expect(window.eventStartRow == 1)
        #expect(window.eventEndRow == 2)
        #expect(!window.continues)
    }

    @Test("Horas quebradas: o bloco fica proporcional e a janela fecha nas horas cheias")
    func partialHours() {
        let window = CalendarEventTimeline(start: date(20, 15), end: date(21, 45), timeZone: utc)
        #expect(window.start == date(19))
        #expect(window.rows == 4)
        #expect(window.eventStartRow == 1.25)
        #expect(window.eventEndRow == 2.75)
    }

    @Test("Evento longo: a janela para em 6 linhas e o bloco segue além dela")
    func longEvent() {
        let window = CalendarEventTimeline(start: date(9), end: date(17), timeZone: utc)
        #expect(window.start == date(8))
        #expect(window.rows == CalendarEventTimeline.maximumRows)
        #expect(window.eventStartRow == 1)
        #expect(window.eventEndRow == Double(window.rows))
        #expect(window.continues)
    }

    @Test("Evento sem duração (início e fim iguais): o mínimo de 3 linhas, com o bloco de altura zero")
    func zeroDuration() {
        let window = CalendarEventTimeline(start: date(20), end: date(20), timeZone: utc)
        #expect(window.rows == CalendarEventTimeline.minimumRows)
        #expect(window.eventStartRow == window.eventEndRow)
        #expect(!window.continues)
    }

    @Test("Fim antes do início (arquivo de fora): vale como sem duração")
    func endBeforeStart() {
        let window = CalendarEventTimeline(start: date(20), end: date(18), timeZone: utc)
        #expect(window.rows == CalendarEventTimeline.minimumRows)
        #expect(window.eventEndRow >= window.eventStartRow)
    }

    @Test("Passa da meia-noite: as linhas contam horas corridas, não do dia")
    func acrossMidnight() {
        let window = CalendarEventTimeline(start: date(23), end: date(2, day: 7), timeZone: utc)
        #expect(window.start == date(22))
        #expect(window.rows == 5)
        #expect(window.eventStartRow == 1)
        #expect(window.eventEndRow == 4)
        #expect(!window.continues)
    }

    @Test("Fuso com meia hora de diferença (Índia): as linhas caem nas horas cheias de lá")
    func halfHourZone() throws {
        let india = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let window = CalendarEventTimeline(start: date(20, in: india), end: date(21, in: india), timeZone: india)
        #expect(window.start == date(19, in: india))
        #expect(window.eventStartRow == 1)
        #expect(window.eventEndRow == 2)
    }

    @Test("As horas das linhas, no formato do local e no fuso pedido")
    func labels() {
        let info = event(from: date(20), to: date(21))
        #expect(
            CalendarEventFormat.timelineLabels(info, locale: portuguese, timeZone: utc) == ["19:00", "20:00", "21:00", "22:00"])
        let sao = TimeZone(identifier: "America/Sao_Paulo")!
        #expect(
            CalendarEventFormat.timelineLabels(info, locale: portuguese, timeZone: sao) == ["16:00", "17:00", "18:00", "19:00"])
    }

    @Test("Dia da semana curto, data por extenso e hora de início")
    func dayTexts() {
        let timed = event(from: date(20), to: date(21))
        #expect(CalendarEventFormat.weekdayText(timed, locale: portuguese, timeZone: utc) == "SEX")
        #expect(CalendarEventFormat.longDateText(timed, locale: portuguese, timeZone: utc) == "sexta-feira, 6 de nov.")
        #expect(CalendarEventFormat.startTimeText(timed, locale: portuguese, timeZone: utc) == "20:00")
    }

    @Test("Dia inteiro: o texto no lugar da hora e o dia no fuso do evento, não no do Mac")
    func allDay() {
        let day = event(from: date(0), to: date(23, 59), allDay: true)
        let sao = TimeZone(identifier: "America/Sao_Paulo")!
        #expect(CalendarEventFormat.startTimeText(day, locale: portuguese, timeZone: sao) == CalendarEventFormat.allDayText)
        #expect(CalendarEventFormat.weekdayText(day, locale: portuguese, timeZone: sao) == "SEX")
        #expect(CalendarEventFormat.longDateText(day, locale: portuguese, timeZone: sao) == "sexta-feira, 6 de nov.")
    }
}
