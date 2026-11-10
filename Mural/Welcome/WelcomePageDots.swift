import SwiftUI

/// Os pontos de página. O número da página vai no rótulo, porque a cor do ponto não chega ao VoiceOver.
struct WelcomePageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { dot in
                Circle()
                    .fill(dot == current ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Página \(current + 1) de \(count)")
        .accessibilityIdentifier("welcome-page-dots")
    }
}
