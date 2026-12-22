import MuralKit
import SwiftUI

/// O cartão de evento pequeno (120 × 120): dia da semana, dia em número grande, hora de início e título. Sem o cabeçalho do app,
/// que não cabe; o ponto no canto diz de qual calendário é.
struct CalendarEventSmallBody: View {
    let event: EventInfo
    let title: String
    let isPast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                CalendarEventDateBlock(
                    caption: CalendarEventFormat.weekdayText(event), day: CalendarEventFormat.dayText(event), isPast: isPast,
                    dayFont: .largeTitle.bold(), alignment: .leading)
                Spacer(minLength: 0)
                Circle().fill(event.accent(isPast: isPast)).frame(width: 8, height: 8).padding(.top, 2)
            }
            Spacer(minLength: 4)
            Text(CalendarEventFormat.startTimeText(event)).font(.caption).foregroundStyle(Theme.cardMetadata).lineLimit(1)
            Text(title).font(.headline).lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
