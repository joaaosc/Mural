import MuralKit
import SwiftUI

/// Corpo do cartão de evento do Calendário. O desenho segue o tamanho em que o cartão é mostrado (`boardCardSize`): pequeno
/// (120 × 120, dia e título), médio (240 × 120, o padrão, com filete na cor do calendário) e grande (240 × 240, data por extenso e
/// linha do tempo). O elemento de acessibilidade é do `CardButton`; a faixa "Apagado no Calendário" também.
struct CalendarEventCard: View {
    let event: EventInfo
    let title: String
    var now: Date = .now
    /// "Sem acesso ao Calendário" quando a permissão foi negada (cartão sem ligação com o app: mostra o último estado).
    var accessNotice: String?

    @Environment(\.boardCardSize) private var shownSize

    private var isPast: Bool { event.end < now }

    var body: some View {
        // O `ZStack` mantém o papel e a acessibilidade fora do `switch`: um modificador sobre o próprio `switch` seria refeito a
        // cada troca de tamanho.
        ZStack(alignment: .topLeading) {
            switch Self.layout(for: shownSize) {
            case .small: CalendarEventSmallBody(event: event, title: title, isPast: isPast)
            case .medium: CalendarEventMediumBody(event: event, title: title, isPast: isPast)
            case .large: CalendarEventLargeBody(event: event, title: title, isPast: isPast)
            }
        }
        .paperSheet()
        .overlay(alignment: .bottomTrailing) {
            if event.identifier.isEmpty {
                // Sem identificador o evento não está ligado ao Calendário (veio de um pacote): fica com o último estado.
                Text("Importado")
                    .font(CardType.caption.weight(.medium))
                    .foregroundStyle(Theme.cardMetadata)
                    .padding(4)
            } else if let accessNotice {
                // No tamanho pequeno o texto cobria o título: fica só o cadeado (o texto vai no rótulo e na dica).
                Group {
                    if Self.layout(for: shownSize) == .small {
                        Image(systemName: "lock.fill")
                    } else {
                        Label(accessNotice, systemImage: "lock.fill")
                    }
                }
                .font(CardType.caption.weight(.medium))
                .foregroundStyle(Theme.cardMetadata)
                .padding(4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    /// O desenho do tamanho mostrado: o tamanho pronto mais parecido com ele. Sem tamanho (pasta, prévia) vale o médio.
    static func layout(for size: CGSize?) -> CalendarCardSize {
        guard let size else { return .medium }
        return CalendarCardSize.nearest(to: BoardSize(width: size.width, height: size.height))
    }
}

#if DEBUG
/// Os instantes das prévias são fixos (e o "agora" também): o evento futuro e o passado não mudam com o relógio.
private enum CalendarEventPreviewData {
    static let now = date(6, 12)

    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    /// Dia inteiro é uma data civil em UTC (o fuso do evento sem fuso guardado).
    static func allDay(_ day: Int) -> (start: Date, end: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: day))!
        return (start, start.addingTimeInterval(86_399))
    }

    /// Futuro com local, passado com local e dia inteiro: o que cada tamanho precisa mostrar.
    static var usual: [(event: EventInfo, title: String)] {
        let holiday = allDay(15)
        return [
            (
                EventInfo(
                    identifier: "a", start: date(6, 20), end: date(6, 21, 30), location: "Sala 3", calendarTitle: "Trabalho",
                    calendarColorHex: "#007AFF"), "Reunião de planejamento"
            ),
            (
                EventInfo(
                    identifier: "b", start: date(5, 9), end: date(5, 10), location: "Café Central", calendarTitle: "Pessoal",
                    calendarColorHex: "#34C759"), "Café com a equipe"
            ),
            (
                EventInfo(
                    identifier: "c", start: holiday.start, end: holiday.end, isAllDay: true, calendarTitle: "Feriados",
                    calendarColorHex: "#FF9500"), "Proclamação da República"
            ),
        ]
    }

    /// Os casos que mais apertam: título longo, evento de oito horas (a linha do tempo corta), de 15 minutos e sem calendário.
    static var tight: [(event: EventInfo, title: String)] {
        [
            (
                EventInfo(
                    identifier: "d", start: date(6, 9), end: date(6, 17), location: "Auditório principal do prédio novo",
                    calendarTitle: "Conferências de tecnologia", calendarColorHex: "#AF52DE"),
                "Conferência anual de engenharia e produto com a diretoria"
            ),
            (EventInfo(identifier: "e", start: date(6, 20, 15), end: date(6, 20, 30)), "Ligar para o banco"),
            (EventInfo(identifier: "f", start: date(6, 23), end: date(7, 2), calendarTitle: "Casa", calendarColorHex: "#FF3B30"), "Jogo"),
        ]
    }
}

/// Uma fileira de cartões de evento, cada um no tamanho `size` e com o ambiente que o mural dá a ele.
private struct CalendarEventPreviewRow: View {
    let size: CalendarCardSize
    let samples: [(event: EventInfo, title: String)]

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ForEach(samples.indices, id: \.self) { index in
                CalendarEventCard(event: samples[index].event, title: samples[index].title, now: CalendarEventPreviewData.now)
                    .frame(width: size.size.width, height: size.size.height)
                    .environment(\.boardCardSize, CGSize(width: size.size.width, height: size.size.height))
            }
        }
        .padding(20)
        .background(Theme.canvas)
    }
}

#Preview("Evento: pequeno", traits: .fixedLayout(width: 440, height: 160)) {
    CalendarEventPreviewRow(size: .small, samples: CalendarEventPreviewData.usual)
}

#Preview("Evento: médio", traits: .fixedLayout(width: 800, height: 160)) {
    CalendarEventPreviewRow(size: .medium, samples: CalendarEventPreviewData.usual)
}

#Preview("Evento: grande", traits: .fixedLayout(width: 800, height: 280)) {
    CalendarEventPreviewRow(size: .large, samples: CalendarEventPreviewData.usual)
}

#Preview("Evento: casos apertados (grande)", traits: .fixedLayout(width: 800, height: 280)) {
    CalendarEventPreviewRow(size: .large, samples: CalendarEventPreviewData.tight)
}

#Preview("Evento: casos apertados (pequeno e médio)", traits: .fixedLayout(width: 800, height: 320)) {
    VStack(alignment: .leading, spacing: 0) {
        CalendarEventPreviewRow(size: .small, samples: CalendarEventPreviewData.tight)
        CalendarEventPreviewRow(size: .medium, samples: CalendarEventPreviewData.tight)
    }
}
#endif
