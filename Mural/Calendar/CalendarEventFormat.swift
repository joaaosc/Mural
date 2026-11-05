import Foundation
import MuralKit

/// Textos de um evento (cartão, folha e voz). Funções puras com local e fuso explícitos, para testar sem depender do Mac.
enum CalendarEventFormat {
    /// "14:00 – 15:30", só a hora de início se o fim é igual, ou "Dia inteiro".
    static func timeText(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        if info.isAllDay { return "Dia inteiro" }
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        let start = info.start.formatted(style)
        guard info.end > info.start else { return start }
        return "\(start) – \(info.end.formatted(style))"
    }

    /// O mês abreviado em maiúsculas, para o bloco de data.
    static func monthText(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).month(.abbreviated)).uppercased(with: locale)
            .replacingOccurrences(of: ".", with: "")
    }

    static func dayText(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).day())
    }

    /// Cabeçalho de dia da folha: "quinta-feira, 6 de novembro".
    static func dayHeader(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).day().month(.wide))
    }

    /// O que a voz lê além do título: o tipo, a data, a hora, o local e o aviso de evento apagado.
    static func spokenParts(_ info: EventInfo, locale: Locale = .current, timeZone: TimeZone = .current) -> [String] {
        var parts = ["Evento do Calendário"]
        parts.append(dayHeader(info.start, locale: locale, timeZone: timeZone))
        parts.append(timeText(info, locale: locale, timeZone: timeZone))
        if let place = info.location, !place.isEmpty { parts.append(place) }
        if info.isMissing { parts.append("não encontrado") }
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

    /// Eventos cujo título contém a busca (sem diferenciar maiúsculas e acentos), agrupados por dia de início, na ordem recebida.
    static func days(_ events: [CalendarEvent], query: String, calendar: Calendar = .current) -> [Day] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [Day] = []
        for event in events where term.isEmpty || event.title.localizedStandardContains(term) {
            let day = calendar.startOfDay(for: event.info.start)
            if let index = result.firstIndex(where: { $0.date == day }) {
                result[index].events.append(event)
            } else {
                result.append(Day(date: day, events: [event]))
            }
        }
        return result
    }
}
