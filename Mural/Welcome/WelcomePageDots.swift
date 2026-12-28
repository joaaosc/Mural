import SwiftUI

/// Indicador de páginas em cápsulas expansíveis: a página ativa se alonga suavemente, respeita claro/escuro e alto contraste,
/// permite clique direto e oferece ajuste pelo VoiceOver. O número da página vai no rótulo, porque a cor não chega ao VoiceOver.
struct WelcomePageDots: View {
    let count: Int
    let current: Int
    var onSelect: ((Int) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { dot in
                let isActive = dot == current
                Capsule(style: .continuous)
                    .fill(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(contrast == .increased ? 0.42 : 0.22)))
                    .frame(width: isActive ? 24 : 7, height: 7)
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                    .onTapGesture { onSelect?(dot) }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Página \(current + 1) de \(count)")
        .accessibilityIdentifier("welcome-page-dots")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSelect?(min(current + 1, count - 1))
            case .decrement: onSelect?(max(current - 1, 0))
            @unknown default: break
            }
        }
    }
}
