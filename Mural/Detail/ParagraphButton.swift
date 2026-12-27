import MuralEditorKit
import StretchText
import SwiftUI

struct ParagraphButton: View {
    let id: StretchID
    let row: MarkdownRowView
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.visualEffectsLevel) private var effects

    var body: some View {
        let animates = effects.allowsTransient(reduceMotion: reduceMotion)
        let help: LocalizedStringKey = row.isOpen ? "Recolher parágrafo" : "Expandir parágrafo"
        Button {
            withAnimation(animates ? .easeInOut(duration: 0.18) : nil, action)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if row.offset == 0 {
                    Image(systemName: row.isOpen ? "chevron.down" : "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                row
                    .id(row.isOpen)
                    .transition(animates ? .modifier(active: ParagraphFade(progress: 0), identity: ParagraphFade(progress: 1)) : .identity)
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.leading, row.offset == 0 ? -22 : 0)
        .accessibilityIdentifier(row.offset == 0 ? "stretch-\(id)" : "stretch-\(id)-\(row.offset)")
        .accessibilityValue(row.isOpen ? "Parágrafo inteiro" : "Só a frase principal")
        .accessibilityHint(Text(help))
        .help(help)
    }
}

@Animatable
private struct ParagraphFade: ViewModifier {
    var progress: Double

    func body(content: Content) -> some View {
        content.colorEffect(
            ShaderLibrary.default.muralParagraphFade(.boundingRect, .float(Float(progress))),
            isEnabled: progress < 1)
    }
}
