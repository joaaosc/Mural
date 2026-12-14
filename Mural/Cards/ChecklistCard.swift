import MuralKit
import SwiftUI

/// Lista em miniatura: título e as primeiras linhas com bolinhas de marcação.
struct ChecklistCard: View {
    let document: ChecklistDocument
    /// Cor da tag do cartão; tinge o papel sem deixá-lo transparente.
    var tint: TagColor? = nil

    /// Linhas mostradas num cartão de 240 pt de altura (o tamanho Normal): 10 pt de margem, título de 2 linhas e linhas de 12 pt
    /// com vão de 3. Nos tamanhos Grande e Extra o cartão ganha espaço, e cabem mais linhas na mesma proporção: a letra não cresce.
    private static let normalHeight: CGFloat = 240
    private static let normalEntryCount = 11

    private func previewEntries(height: CGFloat) -> [ChecklistEntry] {
        let limit = max(Self.normalEntryCount, Int(CGFloat(Self.normalEntryCount) * height / Self.normalHeight))
        var entries: [ChecklistEntry] = []
        entries.reserveCapacity(limit)
        for section in document.sections {
            for entry in section.entries {
                entries.append(entry)
                if entries.count == limit { return entries }
            }
        }
        return entries
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 3) {
                Text(document.title)
                    .font(CardType.title)
                    .lineLimit(2)
                    .padding(.bottom, 3)
                ForEach(previewEntries(height: proxy.size.height)) { entry in
                    HStack(spacing: 5) {
                        Circle()
                            .strokeBorder(.secondary, lineWidth: 0.5)
                            .background(Circle().fill(entry.isDone ? Color.accentColor : .clear))
                            .frame(width: 7, height: 7)
                        Text(entry.text)
                            .font(CardType.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .paperSheet(tint: tint?.color)
    }
}

#if DEBUG
#Preview {
    ChecklistCard(document: SampleBoard.thingsINeed)
        .frame(width: 240, height: 240)
        .padding(40)
        .background(Theme.canvas)
}

#Preview("Grande e Extra") {
    HStack(spacing: 24) {
        ChecklistCard(document: SampleBoard.thingsINeed).frame(width: 300, height: 300)
        ChecklistCard(document: SampleBoard.thingsINeed).frame(width: 360, height: 360)
    }
    .padding(40)
    .background(Theme.canvas)
}

/// Três listas com tag de cor, lado a lado, para conferir quanto a cor tinge o papel.
private struct TintedChecklistCards: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach([TagColor.green, .purple, .orange]) { color in
                ChecklistCard(document: SampleBoard.thingsINeed, tint: color)
                    .frame(width: 240, height: 240)
            }
        }
        .padding(24)
        .background(Theme.canvas)
    }
}

#Preview("Com cor", traits: .fixedLayout(width: 860, height: 300)) {
    TintedChecklistCards()
}

#Preview("Com cor no escuro", traits: .fixedLayout(width: 860, height: 300)) {
    TintedChecklistCards()
        .preferredColorScheme(.dark)
}
#endif
