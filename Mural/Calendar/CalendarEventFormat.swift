import Foundation
import MuralKit

/// Textos de um evento (cartão, folha e voz). Funções puras com local e fuso explícitos, para testar sem depender do Mac.
/// Evento de dia inteiro é uma data civil: formata no fuso guardado no evento (UTC se faltar), senão mudar de fuso o levaria
/// para o dia vizinho. Com hora, vale o fuso pedido (o do Mac).
///
/// Os textos ficam memorizados por evento, local e fuso: o cartão redesenha a cada rolagem e criar formatadores é caro.
enum CalendarEventFormat {
    private struct Key: Hashable {
        var kind: UInt8
        var start: Date
        var end: Date
        var isAllDay: Bool
        var zone: String
        var locale: String
    }

    private static var memo: [Key: String] = [:]

    private static func cached(_ kind: UInt8, _ info: EventInfo, _ locale: Locale, _ zone: TimeZone, make: () -> String) -> String {
        let key = Key(
            kind: kind, start: info.start, end: info.end, isAllDay: info.isAllDay, zone: zone.identifier,
            locale: locale.identifier)
        if let text = memo[key] { return text }
        if memo.count >= 512 { memo.removeAll(keepingCapacity: true) }
        let text = make()
        memo[key] = text
        return text
    }

    /// O fuso em que o texto do evento é formatado.
    static func zone(for info: EventInfo, default zone: TimeZone) -> TimeZone {
        info.isAllDay ? info.eventTimeZone : zone
    }

    /// O texto de um evento de dia inteiro, onde os outros mostram a hora.
    static let allDayText = String(localized: "Dia inteiro", comment: "Rótulo de um evento sem hora marcada")

    /// "14:00 – 15:30", só a hora de início se o fim é igual, ou "Dia inteiro".
    static func timeText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        if info.isAllDay { return allDayText }
        return cached(0, info, locale, timeZone) {
            let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
            let start = info.start.formatted(style)
            guard info.end > info.start else { return start }
            return "\(start) – \(info.end.formatted(style))"
        }
    }

    /// Só a hora de início ("14:00"), ou "Dia inteiro": o cartão pequeno não tem largura para o intervalo.
    static func startTimeText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        if info.isAllDay { return allDayText }
        return cached(3, info, locale, timeZone) {
            info.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
        }
    }

    /// O dia da semana abreviado em maiúsculas ("SEX"), para o bloco de data do cartão pequeno.
    static func weekdayText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let zone = zone(for: info, default: timeZone)
        return cached(4, info, locale, zone) {
            info.start.formatted(Date.FormatStyle(locale: locale, timeZone: zone).weekday(.abbreviated)).uppercased(with: locale)
                .replacingOccurrences(of: ".", with: "")
        }
    }

    /// A data por extenso do cartão grande: "sexta-feira, 6 de nov.".
    static func longDateText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let zone = zone(for: info, default: timeZone)
        return cached(5, info, locale, zone) {
            info.start.formatted(Date.FormatStyle(locale: locale, timeZone: zone).weekday(.wide).day().month(.abbreviated))
        }
    }

    /// A hora de cada linha da linha do tempo do cartão grande (`CalendarEventTimeline`), de cima para baixo: "19:00", "20:00"…
    /// Memorizada de uma vez, uma linha por hora: a janela só depende do evento e do fuso, que já estão na chave.
    static func timelineLabels(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> [String] {
        let joined = cached(6, info, locale, timeZone) {
            let window = CalendarEventTimeline(start: info.start, end: info.end, timeZone: timeZone)
            let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
            return window.lineDates.map { $0.formatted(style) }.joined(separator: "\n")
        }
        return joined.components(separatedBy: "\n")
    }

    /// O mês abreviado em maiúsculas, para o bloco de data.
    static func monthText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let zone = zone(for: info, default: timeZone)
        return cached(1, info, locale, zone) {
            info.start.formatted(Date.FormatStyle(locale: locale, timeZone: zone).month(.abbreviated)).uppercased(with: locale)
                .replacingOccurrences(of: ".", with: "")
        }
    }

    static func dayText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let zone = zone(for: info, default: timeZone)
        return cached(2, info, locale, zone) { info.start.formatted(Date.FormatStyle(locale: locale, timeZone: zone).day()) }
    }

    /// Cabeçalho de dia da folha: "quinta-feira, 6 de novembro".
    static func dayHeader(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).day().month(.wide))
    }

    /// O que a voz lê além do título: o tipo, a data, a hora, o local e o aviso de evento apagado.
    static func spokenParts(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> [String] {
        var parts = [String(localized: "Evento do Calendário", comment: "Tipo de item lido em voz alta")]
        parts.append(dayHeader(info.start, locale: locale, timeZone: zone(for: info, default: timeZone)))
        parts.append(timeText(info, locale: locale, timeZone: timeZone))
        if let place = info.location, !place.isEmpty { parts.append(place) }
        if info.isMissing {
            parts.append(String(localized: "apagado no Calendário", comment: "Estado falado de um evento removido no app Calendário"))
        }
        return parts
    }
}

/// Agrupa e filtra os eventos da folha de escolha. Pura, para testar.
enum CalendarEventGrouping {
    struct Day: Identifiable {
        var date: Date
        var events: [CalendarEvent]
        var id: Date { date }
    }

    /// Eventos (do calendário `calendarID`, ou de todos) cujo título contém a busca (sem diferenciar maiúsculas e acentos), agrupados por dia de início, na ordem recebida.
    static func days(_ events: [CalendarEvent], query: String, calendarID: String? = nil, calendar: Calendar = .current) -> [Day] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [Day] = []
        for event in events
        where (calendarID == nil || event.calendarID == calendarID) && (term.isEmpty || event.title.localizedStandardContains(term)) {
            // O dia civil no fuso certo do evento (dia inteiro: o dele); a chave é o início desse dia no calendário pedido.
            var eventCalendar = calendar
            eventCalendar.timeZone = CalendarEventFormat.zone(for: event.info, default: calendar.timeZone)
            let parts = eventCalendar.dateComponents([.year, .month, .day], from: event.info.start)
            let day = calendar.date(from: parts) ?? calendar.startOfDay(for: event.info.start)
            if let index = result.firstIndex(where: { $0.date == day }) {
                result[index].events.append(event)
            } else {
                result.append(Day(date: day, events: [event]))
            }
        }
        return result
    }
}
