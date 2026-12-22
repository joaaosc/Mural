import MuralKit
import SwiftUI

/// A linha do tempo do cartão grande: uma linha por hora, com a hora ao lado, e o bloco do evento posicionado pelo início e pelo
/// fim (`CalendarEventTimeline`). Ocupa o espaço que o cartão deixar; as linhas dividem a altura por igual.
struct CalendarEventTimelineView: View {
    let event: EventInfo
    let title: String
    let isPast: Bool

    @Environment(\.locale) private var locale

    private let labelHeight: CGFloat = 12
    private let gap: CGFloat = 6
    /// Um evento curto (15 min) ainda precisa de uma linha de texto.
    private let minimumBlockHeight: CGFloat = 24

    /// A largura da coluna das horas. No relógio de 24 h, "19:00" ocupa uns 30 pt em `caption2` e cabe em 34. A hora de 12 h
    /// ("12:00 AM" chega a 47 pt) e as de outros relógios com o período do dia passam de 5 caracteres e pedem a coluna larga; o
    /// `minimumScaleFactor` fica só para o que ainda passar (o hindi, com 51 pt, encolhe um pouco).
    static func labelWidth(for labels: [String]) -> CGFloat {
        labels.contains { $0.count > 5 } ? 50 : 34
    }

    var body: some View {
        let window = CalendarEventTimeline(start: event.start, end: event.end, timeZone: .current)
        let labels = CalendarEventFormat.timelineLabels(event, locale: locale)
        let labelWidth = Self.labelWidth(for: labels)
        GeometryReader { geometry in
            // A primeira e a última hora ficam meia letra para dentro: a hora é centrada na linha dela.
            let inset = labelHeight / 2
            let rowHeight = max(geometry.size.height - labelHeight, 0) / CGFloat(window.rows)
            let lineStart = labelWidth + gap
            let blockTop = inset + CGFloat(window.eventStartRow) * rowHeight
            let blockHeight = max(CGFloat(window.eventEndRow - window.eventStartRow) * rowHeight, minimumBlockHeight)
            ZStack(alignment: .topLeading) {
                ForEach(labels.indices, id: \.self) { index in
                    let y = inset + CGFloat(index) * rowHeight
                    Text(labels[index])
                        .font(CardType.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.cardMetadata)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: labelWidth, height: labelHeight, alignment: .trailing)
                        .offset(y: y - labelHeight / 2)
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: max(geometry.size.width - lineStart, 0), height: 1)
                        .offset(x: lineStart, y: y - 0.5)
                }
                CalendarEventBlock(event: event, title: title, isPast: isPast, continues: window.continues)
                    .frame(width: max(geometry.size.width - lineStart, 0), height: blockHeight)
                    .offset(x: lineStart, y: blockTop)
            }
        }
    }
}

#if DEBUG
/// A linha do tempo no relógio de 24 h (pt_BR) e no de 12 h (en_US), com a hora mais larga ("12:00 AM") na última linha.
private struct CalendarEventTimelineClocksPreview: View {
    private let event: EventInfo = {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 22))!
        return EventInfo(identifier: "p", start: start, end: start.addingTimeInterval(3_600), calendarColorHex: "#007AFF")
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ForEach(["pt_BR", "en_US"], id: \.self) { identifier in
                CalendarEventTimelineView(event: event, title: "Jantar", isPast: false)
                    .padding(10)
                    .frame(width: 240, height: 150)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.cardCorner))
                    .environment(\.locale, Locale(identifier: identifier))
            }
        }
        .padding(20)
        .background(Theme.canvas)
    }
}

#Preview("Linha do tempo: 24 h e 12 h", traits: .fixedLayout(width: 560, height: 190)) {
    CalendarEventTimelineClocksPreview()
}
#endif
