import SwiftUI

/// A luz de fundo do papel (shader Metal `muralPaperLight`): um jogo de luz muito lento e suave por baixo dos cartões do mural,
/// como papel sob luz natural. É o efeito de fundo do app, então tem as regras dele: UMA camada por janela, no máximo 20 quadros
/// por segundo (aqui, 4), fora da árvore (nada montado) quando não há quem olhe, e com variação de luminância de no máximo
/// ~3 %.
nonisolated enum PaperLight {
    /// Quadros por segundo da animação (`TimelineView`), bem abaixo do teto de 20: a luz anda ~10 pt por segundo, então 4 quadros por
    /// segundo dão saltos de ~2,5 pt (invisíveis num degradê tão largo e fraco). Medido em Debug com o mural parado: 4 quadros/s
    /// custaram ~0,1 a 1 % de um núcleo (desligado: ~0 %); 5, 10 e 20 custaram 12 a 15 % numa rodada anterior (talvez com ruído de GPU de outro trabalho), então não suba disso sem medir de novo.
    static let framesPerSecond = 4.0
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
        /// Rolagem, pinça de zoom ou arrasto de cartão em andamento, ou uma pasta em foco: o mural já está se mexendo (ou
        /// esmaecido), e o quadro é todo do conteúdo.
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

/// O que o canvas sabe e a camada de luz precisa: rolagem, arrasto, pinça e pasta em foco de agora e se há página por cima. Fica fora do canvas
/// para o canvas não ser reavaliado a cada mudança (só a camada de luz lê estes valores); cada campo muda só na transição
/// (começou, parou), nunca a cada quadro.
@MainActor
@Observable
final class PaperLightActivity {
    var isScrolling = false
    var isDragging = false
    var isPinching = false
    var isCovered = false
    /// Uma pasta em foco: o véu (`FolderFocusVeil`) esmaece o mural, e a luz por baixo não precisa andar.
    var isFocusingFolder = false

    var isBusy: Bool { isScrolling || isDragging || isPinching || isFocusingFolder }
}

/// A camada de luz: UMA, no fundo do mural (por cima do degradê, por baixo dos cartões). O retângulo, o relógio e o filtro Metal só
/// existem na árvore enquanto a luz anda (entra e sai por transição de opacidade); fora disso a camada é um contêiner vazio, sem
/// nada a desenhar. Não recebe cliques e não existe para a acessibilidade.
struct PaperLightLayer: View {
    let activity: PaperLightActivity

    @AppStorage(VisualEffectsLevel.storageKey) private var levelName = VisualEffectsLevel.default.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// A luz está na árvore (entrando ou andando). Falso: nada montado.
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
        ZStack {
            if isRunning {
                TimelineView(.animation(minimumInterval: 1 / PaperLight.framesPerSecond)) { timeline in
                    Rectangle()
                        .fill(.black)
                        .colorEffect(
                            ShaderLibrary.default.muralPaperLight(
                                .float(Float(max(0, timeline.date.timeIntervalSince(runStart)))),
                                .float(PaperLight.maximumStrength), .color(tone)))
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
