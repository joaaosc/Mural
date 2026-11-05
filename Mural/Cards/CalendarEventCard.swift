import MuralKit
import SwiftUI

/// Corpo do cartão de evento (240 × 120): bloco de data à esquerda, título, hora e local à direita. O elemento de acessibilidade
/// é do `CardButton`; a faixa "Apagado no Calendário" também.
struct CalendarEventCard: View {
    let event: EventInfo
    let title: String
    var now: Date = .now

    private var isPast: Bool { event.end < now }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AppLinkHeader(app: .calendar)
                Spacer(minLength: 0)
                // O calendário vai na linha do cabeçalho: no corpo, o título perderia a segunda linha (o cartão tem 120 pt).
                if let name = event.calendarTitle, !name.isEmpty {
                    HStack(spacing: 3) {
                        Circle().fill(Color(hex: event.calendarColorHex)).frame(width: 6, height: 6)
                        Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityHidden(true)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                dateBlock
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(2)
                    Text(CalendarEventFormat.timeText(event)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let place = event.location, !place.isEmpty {
                        Text(place).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    /// Mês em vermelho do sistema (cinza se o evento passou) e o dia grande.
    private var dateBlock: some View {
        VStack(spacing: 0) {
            Text(CalendarEventFormat.monthText(event.start))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isPast ? Color.secondary : Color(nsColor: .systemRed))
            Text(CalendarEventFormat.dayText(event.start))
                .font(.title.bold())
                .foregroundStyle(isPast ? Color.secondary : Color.primary)
        }
        .frame(width: 40)
    }
}

#if DEBUG
#Preview("Evento do Calendário", traits: .fixedLayout(width: 560, height: 180)) {
    HStack(spacing: 20) {
        CalendarEventCard(
            event: EventInfo(
                identifier: "x", start: .now.addingTimeInterval(86_400), end: .now.addingTimeInterval(90_000), location: "Sala 3",
                calendarTitle: "Trabalho", calendarColorHex: "#007AFF"),
            title: "Reunião de planejamento"
        )
        .frame(width: 240, height: 120)
        CalendarEventCard(
            event: EventInfo(
                identifier: "y", start: .now.addingTimeInterval(-90_000), end: .now.addingTimeInterval(-86_400), isAllDay: true),
            title: "Feriado"
        )
        .frame(width: 240, height: 120)
    }
    .padding(20)
}
#endif
