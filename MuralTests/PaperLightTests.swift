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

    @Test("A variação de luminância não passa de 3 % e a animação não passa de 4 quadros por segundo")
    func budget() {
        #expect(PaperLight.maximumStrength <= 0.03)
        #expect(PaperLight.framesPerSecond <= 4)
    }

    @Test("A luz espera ficar calma, anda pelo prazo e descansa; qualquer atividade (allowed falso) a tira")
    func lightRestsAfterTheDelay() {
        let calm = PaperLight.resumeDelay
        let rest = PaperLight.restDelay
        #expect(PaperLight.stage(allowed: true, quietFor: .zero) == .hidden)
        #expect(PaperLight.stage(allowed: true, quietFor: calm) == .animating)
        #expect(PaperLight.stage(allowed: true, quietFor: calm + rest - .milliseconds(1)) == .animating)
        #expect(PaperLight.stage(allowed: true, quietFor: calm + rest) == .resting)
        #expect(PaperLight.stage(allowed: true, quietFor: calm + rest + .seconds(3600)) == .resting)
        // Atividade: `allowed` cai e a contagem recomeça, em qualquer ponto do ciclo.
        #expect(PaperLight.stage(allowed: false, quietFor: calm + rest) == .hidden)
        #expect(PaperLight.stage(allowed: false, quietFor: calm) == .hidden)
        // Prazo injetável.
        #expect(PaperLight.stage(allowed: true, quietFor: calm + .seconds(2), restAfter: .seconds(2)) == .resting)
    }

    @Test("A luz anda no máximo 8 s depois da última atividade, mesmo trocando de aba a cada 2,5 s")
    func walkDeadlineIsPerProcess() {
        var ends: Date?
        var walks = 0
        let t0 = Date.now
        for k in 0..<10 {
            let now = t0.addingTimeInterval(2.5 * Double(k) + 0.9)
            let walk = PaperLight.walk(endsAt: ends, now: now)
            ends = walk.endsAt
            if PaperLight.stage(allowed: true, quietFor: PaperLight.resumeDelay, restAfter: walk.restAfter) == .animating {
                walks += 1
            }
        }
        #expect(walks == 4)
        #expect(PaperLight.walk(endsAt: nil, now: t0).restAfter == PaperLight.restDelay)
    }

    @Test("Se o relógio do Mac voltar para trás, a luz não anda mais que o prazo de descanso")
    func walkDeadlineSurvivesClockGoingBack() {
        let t0 = Date.now
        let end = t0.addingTimeInterval(8)
        // O relógio voltou uma hora: o prazo guardado ficou 1 h e 8 s à frente.
        let walk = PaperLight.walk(endsAt: end, now: t0.addingTimeInterval(-3_600))
        #expect(walk.restAfter == PaperLight.restDelay)
    }

    @Test("O tempo do shader soma só os trechos em que a luz andou: parar e voltar não dá salto")
    func phaseIsContinuousAcrossRest() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        var phase = PaperLight.Phase()
        phase.resume(at: t0)
        #expect(phase.seconds(at: t0.addingTimeInterval(5)) == 5)
        phase.pause(at: t0.addingTimeInterval(8))
        #expect(phase.seconds(at: t0.addingTimeInterval(500)) == 8)
        phase.resume(at: t0.addingTimeInterval(600))
        #expect(phase.seconds(at: t0.addingTimeInterval(602)) == 10)
        // Retomar de novo não reinicia o trecho em andamento.
        phase.resume(at: t0.addingTimeInterval(601))
        #expect(phase.seconds(at: t0.addingTimeInterval(602)) == 10)
    }
}
