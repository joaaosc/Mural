import MuralKit
import SwiftUI

/// O cartão de evento grande (240 × 240): o cabeçalho do app e do calendário, a data por extenso, a linha do tempo em volta do
/// evento (ou a faixa, se dura o dia inteiro) e o local embaixo.
struct CalendarEventLargeBody: View {
    let event: EventInfo
    let title: String
    let isPast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CalendarEventHeader(event: event)
            Text(CalendarEventFormat.longDateText(event))
                .font(.headline)
                .foregroundStyle(isPast ? Theme.cardMetadata : Color(nsColor: .systemRed))
                .lineLimit(1)
            if event.isAllDay {
                CalendarEventBlock(event: event, title: title, isPast: isPast, titleFont: .title3.bold())
            } else {
                CalendarEventTimelineView(event: event, title: title, isPast: isPast)
            }
            if let place = event.location, !place.isEmpty {
                Label(place, systemImage: "mappin").font(.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
