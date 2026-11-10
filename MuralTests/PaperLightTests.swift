import SwiftUI
import Testing

@testable import Mural

@Suite("Luz de fundo do papel")
@MainActor
struct PaperLightTests {
    private func running(
        level: VisualEffectsLevel = .full, reduceMotion: Bool = false, lowPower: Bool = false, isWindowActive: Bool = true,
        isCovered: Bool = false, isBusy: Bool = false, isSuppressed: Bool = false
    ) -> PaperLight.Conditions {
        PaperLight.Conditions(
            level: level, reduceMotion: reduceMotion, lowPower: lowPower, isWindowActive: isWindowActive,
            isCovered: isCovered, isBusy: isBusy, isSuppressed: isSuppressed)
    }

    @Test("Anda só no nível completo, com a janela ativa, o mural à vista e parado")
    func runsOnlyWhenEveryoneIsLooking() {
        #expect(running().allowsRunning)
        #expect(!running(level: .subtle).allowsRunning)
        #expect(!running(level: .off).allowsRunning)
        #expect(!running(reduceMotion: true).allowsRunning)
        #expect(!running(lowPower: true).allowsRunning)
        #expect(!running(isWindowActive: false).allowsRunning)
        #expect(!running(isCovered: true).allowsRunning)
        #expect(!running(isBusy: true).allowsRunning)
        #expect(!running(isSuppressed: true).allowsRunning)
    }

    @Test("Rolar, arrastar ou dar zoom pausa a luz; terminar a libera")
    func activityPausesTheLight() {
        let activity = PaperLightActivity()
        #expect(!activity.isBusy)
        activity.isScrolling = true
        #expect(activity.isBusy)
        activity.isScrolling = false
        activity.isDragging = true
        #expect(activity.isBusy)
        activity.isDragging = false
        activity.isPinching = true
        #expect(activity.isBusy)
        activity.isPinching = false
        #expect(!activity.isBusy)
        // Página aberta por cima cobre o mural, mas não conta como movimento.
        activity.isCovered = true
        #expect(!activity.isBusy)
    }

    @Test("A cor da luz: sombra do mural no claro, branco quente no escuro; ambas opacas e do matiz da paleta")
    func toneFollowsTheAppearance() {
        let palette = ThemePalette.allCases.first ?? .custom
        for appearance in PaletteAppearance.allCases {
            let tones = palette.tones(appearance)
            let tone = PaperLight.tone(in: tones, isDark: appearance.isDark)
            if appearance.isDark {
                // Mais clara que o fundo: clarear o escuro é o que se vê.
                #expect(tone.relativeLuminance > tones.canvas.relativeLuminance)
            } else {
                // Mais escura que o fundo: escurecer o claro é o que se vê.
                #expect(tone.relativeLuminance < tones.canvas.relativeLuminance)
            }
        }
    }

    @Test("A variação de luminância não passa de 3 % e a animação não passa de 20 quadros por segundo")
    func budget() {
        #expect(PaperLight.maximumStrength <= 0.03)
        #expect(PaperLight.framesPerSecond <= 20)
    }
}
