import MuralKit
import SwiftUI

/// A linha do tempo do cartão grande: uma linha por hora, com a hora ao lado, e o bloco do evento posicionado pelo início e pelo
/// fim (`CalendarEventTimeline`). Ocupa o espaço que o cartão deixar; as linhas dividem a altura por igual.
struct CalendarEventTimelineView: View {
    let event: EventInfo
    let title: String
    let isPast: Bool

    private let labelWidth: CGFloat = 34
    private let labelHeight: CGFloat = 12
    private let gap: CGFloat = 6
    /// Um evento curto (15 min) ainda precisa de uma linha de texto.
    private let minimumBlockHeight: CGFloat = 24

    var body: some View {
        let window = CalendarEventTimeline(start: event.start, end: event.end, timeZone: .current)
        let labels = CalendarEventFormat.timelineLabels(event)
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
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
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
