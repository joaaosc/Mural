import MuralKit
import SwiftUI

/// O cartão de evento médio (240 × 120, o padrão): o cabeçalho do app e do calendário, e embaixo um filete na cor do calendário,
/// o bloco de data, o título, a hora e o local.
struct CalendarEventMediumBody: View {
    let event: EventInfo
    let title: String
    let isPast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CalendarEventHeader(event: event)
            HStack(alignment: .top, spacing: 8) {
                Capsule().fill(event.accent(isPast: isPast)).frame(width: 3)
                CalendarEventDateBlock(
                    caption: CalendarEventFormat.monthText(event), day: CalendarEventFormat.dayText(event), isPast: isPast,
                    dayFont: .title.bold()
                )
                .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(2)
                    Text(CalendarEventFormat.timeText(event)).font(.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
                    if let place = event.location, !place.isEmpty {
                        Text(place).font(CardType.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            // O filete tem a altura do texto, e não a do cartão: a linha ocupa só o que o conteúdo pede.
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
