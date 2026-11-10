import SwiftUI

/// A luz de fundo do papel (shader Metal `muralPaperLight`): um jogo de luz muito lento e suave por baixo dos cartões do mural,
/// como papel sob luz natural. É o efeito de fundo do app, então tem as regras dele: UMA camada por janela, no máximo 20 quadros
/// por segundo, pausada (filtro desligado, sem desenhar nada) quando não há quem olhe, e com variação de luminância de no máximo
/// ~3 %.
nonisolated enum PaperLight {
    /// Teto de quadros por segundo da animação (`TimelineView`).
    static let framesPerSecond = 20.0
    /// O alfa máximo do véu de luz, e com ele a variação máxima de luminância.
    static let maximumStrength: Float = 0.03
    /// Quanto o mural fica calmo (sem rolagem, zoom ou arrasto) antes de a luz voltar: rolar e parar em seguida não liga e desliga.
    static let resumeDelay: Duration = .milliseconds(900)
    /// Entrar devagar, sair rápido: sair rápido é o que tira o filtro do caminho de quem começou a rolar.
    static let fadeInDuration = 1.6
    static let fadeOutDuration = 0.3

    /// `-uiTestingAmbientEffects` (junto de `-uiTesting`): liga a luz de fundo nos testes de interface e nas capturas, onde ela
    /// fica desligada. Uma animação que nunca para impede o XCTest de achar o app ocioso, e a janela de uma captura em segundo
    /// plano nunca é a ativa.
    static let testingFlag = "-uiTestingAmbientEffects"

    /// O que decide se a luz anda agora. Tudo o que não for "sim" para andar a pausa.
    struct Conditions: Equatable {
        var level: VisualEffectsLevel
        var reduceMotion: Bool
        var lowPower: Bool
        /// A janela é a ativa (a de teclado). Uma janela atrás de outra, minimizada ou de outro app não precisa de luz.
        var isWindowActive: Bool
        /// Uma pasta ou página aberta cobre o mural: ele nem aparece.
        var isCovered: Bool
        /// Rolagem, pinça de zoom ou arrasto de cartão em andamento: o mural já está se mexendo, e o quadro é todo do conteúdo.
        var isBusy: Bool
        /// Teste de interface ou captura sem `testingFlag`.
        var isSuppressed: Bool

        var allowsRunning: Bool {
            !isSuppressed && !isCovered && !isBusy && isWindowActive
                && level.allowsAmbient(reduceMotion: reduceMotion, lowPower: lowPower)
        }
    }

    /// Se o app foi aberto para teste de interface sem ligar a luz de fundo.
    @MainActor static var isSuppressedByTesting: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return LaunchConfiguration.isUITesting && !arguments.contains(testingFlag)
    }

    /// Se a janela conta como ativa: a de teclado, ou qualquer uma quando a captura liga a luz pelo argumento.
    @MainActor static func isWindowActive(_ state: ControlActiveState) -> Bool {
        state == .key || ProcessInfo.processInfo.arguments.contains(testingFlag)
    }

    /// A cor da luz, uma cor opaca que o alfa do shader dilui: no claro uma sombra do próprio mural (um tom mais escuro do mesmo
    /// matiz, como a sombra dos cartões), no escuro um branco quente (o próprio fundo clareado). Clarear o papel claro não se vê;
    /// escurecer o escuro tampouco.
    static func tone(in tones: PaletteTones, isDark: Bool) -> PaletteRGB {
        isDark ? tones.canvas.mixed(with: .white, fraction: 0.85) : tones.shadow
    }
}

/// O que o canvas sabe e a camada de luz precisa: rolagem, arrasto e pinça de agora e se há página por cima. Fica fora do canvas
/// para o canvas não ser reavaliado a cada mudança (só a camada de luz lê estes valores); cada campo muda só na transição
/// (começou, parou), nunca a cada quadro.
@MainActor
@Observable
final class PaperLightActivity {
    var isScrolling = false
    var isDragging = false
    var isPinching = false
    var isCovered = false

    var isBusy: Bool { isScrolling || isDragging || isPinching }
}

/// A camada de luz: um `Rectangle` por baixo dos cartões (no fundo do mural, por cima do degradê), com o filtro ligado só
/// enquanto a luz anda ou entra e sai. Não recebe cliques e não existe para a acessibilidade.
struct PaperLightLayer: View {
    let activity: PaperLightActivity

    @AppStorage(VisualEffectsLevel.storageKey) private var levelName = VisualEffectsLevel.default.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// A luz está ligada (entrando ou andando). Falso: o filtro sai de cena depois da saída suave.
    @State private var isRunning = false
    /// O instante em que a luz começou a andar desta vez; o tempo do shader conta daqui.
    @State private var runStart = Date.now

    var body: some View {
        let conditions = PaperLight.Conditions(
            level: VisualEffectsLevel(rawValue: levelName) ?? .default, reduceMotion: reduceMotion, lowPower: lowPower,
            isWindowActive: PaperLight.isWindowActive(controlActiveState), isCovered: activity.isCovered,
            isBusy: activity.isBusy, isSuppressed: PaperLight.isSuppressedByTesting)
        let allowed = conditions.allowsRunning
        let appearance = PaletteAppearance(colorScheme: colorScheme, contrast: contrast)
        let tone = PaperLight.tone(in: ThemeStore.shared.palette.tones(appearance), isDark: appearance.isDark).color()
        TimelineView(.animation(minimumInterval: 1 / PaperLight.framesPerSecond, paused: !isRunning)) { timeline in
            Rectangle()
                .fill(.black)
                .modifier(
                    PaperLightPass(
                        amount: isRunning ? 1 : 0, elapsed: Float(max(0, timeline.date.timeIntervalSince(runStart))),
                        tone: tone))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: allowed) {
            guard allowed else {
                withAnimation(.easeOut(duration: PaperLight.fadeOutDuration)) { isRunning = false }
                return
            }
            try? await Task.sleep(for: PaperLight.resumeDelay)
            guard !Task.isCancelled else { return }
            runStart = .now
            withAnimation(.easeInOut(duration: PaperLight.fadeInDuration)) { isRunning = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

/// O filtro da luz, com a entrada e a saída suaves (`amount` de 0 a 1 animado). Em 0 o filtro fica desligado e a camada nem é
/// desenhada: um `Rectangle` preto sem o filtro cobriria o mural.
@Animatable
struct PaperLightPass: ViewModifier {
    var amount: Double
    @AnimatableIgnored var elapsed: Float
    @AnimatableIgnored var tone: Color

    func body(content: Content) -> some View {
        content
            .colorEffect(
                ShaderLibrary.default.muralPaperLight(
                    .float(elapsed), .float(Float(amount) * PaperLight.maximumStrength), .color(tone)),
                isEnabled: amount > 0.001
            )
            .opacity(amount > 0.001 ? 1 : 0)
    }
}
