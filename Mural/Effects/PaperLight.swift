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
    /// Quanto a luz anda depois de começar (mural aberto, janela principal, rolagem ou arrasto terminados) antes de descansar: parada
    /// no último quadro, sem relógio. Com o mural parado, o relógio dela puxava ~87 atualizações dos controles de vidro da janela por
    /// quadro (13 % de um núcleo em repouso); 8 s bastam para a luz se firmar sem ficar custando para sempre.
    static let restDelay: Duration = .seconds(8)
    /// Quando a caminhada da luz acaba, para o processo inteiro: começa na primeira vez que a luz anda depois de uma atividade no
    /// papel e não se renova ao trocar de aba, fechar pasta ou voltar à janela (a camada nasce de novo e não saberia). `nil`: a
    /// próxima vez que a luz andar começa um prazo novo. Rolar, pinçar ou arrastar põe `nil`.
    @MainActor static var walkEndsAt: Date?
    /// O prazo (o guardado, ou um novo de `restDelay`) e quanto ainda falta andar a partir de `now`.
    static func walk(endsAt: Date?, now: Date) -> (endsAt: Date, restAfter: Duration) {
        let rest = TimeInterval(restDelay.components.seconds)
        let end = endsAt ?? now.addingTimeInterval(rest)
        // Limitada ao descanso: se o relógio do Mac voltar, o prazo guardado ficaria horas à frente.
        return (end, .seconds(min(rest, max(0, end.timeIntervalSince(now)))))
    }
    /// Entrar devagar, sair rápido: sair rápido é o que tira o filtro do caminho de quem começou a rolar.
    static let fadeInDuration = 1.6
    static let fadeOutDuration = 0.3

    #if DEBUG
    /// `-uiTestingAmbientEffects` (junto de `-uiTesting`): liga a luz de fundo nos testes de interface e nas capturas, onde ela
    /// fica desligada. Uma animação que nunca para impede o XCTest de achar o app ocioso, e a janela de uma captura em segundo
    /// plano nunca é a ativa.
    static let testingFlag = "-uiTestingAmbientEffects"
    #endif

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

    /// Em que ponto do ciclo a luz está, `quietFor` depois de as condições passarem a permitir andar.
    enum Stage: Equatable {
        /// Fora da árvore: não permitida, ou ainda esperando o mural ficar calmo.
        case hidden
        /// Visível, com o relógio rodando.
        case animating
        /// Visível e parada no último quadro, sem relógio.
        case resting
    }

    /// A decisão do ciclo, pura: a atividade (`allowed` cai) recomeça a contagem, e o repouso só vem depois de `restAfter` andando.
    static func stage(allowed: Bool, quietFor: Duration, restAfter: Duration = restDelay) -> Stage {
        guard allowed, quietFor >= resumeDelay else { return .hidden }
        return quietFor >= resumeDelay + restAfter ? .resting : .animating
    }

    /// O tempo do shader, contínuo entre andar e descansar: soma só os trechos em que a luz andou, então parar e voltar não dá salto.
    struct Phase: Equatable {
        private(set) var accumulated: TimeInterval = 0
        private(set) var startedAt: Date?

        mutating func resume(at now: Date) {
            if startedAt == nil { startedAt = now }
        }

        mutating func pause(at now: Date) {
            guard let startedAt else { return }
            accumulated += max(0, now.timeIntervalSince(startedAt))
            self.startedAt = nil
        }

        func seconds(at now: Date) -> TimeInterval {
            accumulated + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        }
    }

    /// Se o app foi aberto para teste de interface sem ligar a luz de fundo.
    @MainActor static var isSuppressedByTesting: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return LaunchConfiguration.isUITesting && !arguments.contains(testingFlag)
        #else
        false
        #endif
    }

    /// Se a janela conta como ativa: a de teclado, ou qualquer uma quando a captura liga a luz pelo argumento.
    @MainActor static func isWindowActive(_ state: ControlActiveState) -> Bool {
        #if DEBUG
        state == .key || ProcessInfo.processInfo.arguments.contains(testingFlag)
        #else
        state == .key
        #endif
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
    /// A luz está na árvore (entrando, andando ou descansando parada).
    @State private var isShown = false
    /// O relógio está rodando; falso com a luz parada no último quadro.
    @State private var isAnimating = false
    @State private var phase = PaperLight.Phase()

    var body: some View {
        let conditions = PaperLight.Conditions(
            level: VisualEffectsLevel(rawValue: levelName) ?? .default, reduceMotion: reduceMotion, lowPower: lowPower,
            isWindowActive: PaperLight.isWindowActive(controlActiveState), isCovered: activity.isCovered,
            isBusy: activity.isBusy, isSuppressed: PaperLight.isSuppressedByTesting)
        let allowed = conditions.allowsRunning
        let appearance = PaletteAppearance(colorScheme: colorScheme, contrast: contrast)
        let tone = PaperLight.tone(in: ThemeStore.shared.palette.tones(appearance), isDark: appearance.isDark).color()
        ZStack {
            if isShown {
                PaperLightFrame(phase: phase, isAnimating: isAnimating, tone: tone)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: allowed) {
            // `allowed` mudou: a contagem recomeça. Pausa, calma e repouso saem de `PaperLight.stage`.
            apply(PaperLight.stage(allowed: allowed, quietFor: .zero))
            guard allowed else { return }
            do { try await Task.sleep(for: PaperLight.resumeDelay) } catch { return }
            guard !Task.isCancelled else { return }
            let walk = PaperLight.walk(endsAt: PaperLight.walkEndsAt, now: .now)
            PaperLight.walkEndsAt = walk.endsAt
            apply(PaperLight.stage(allowed: true, quietFor: PaperLight.resumeDelay, restAfter: walk.restAfter))
            guard walk.restAfter > .zero else { return }
            do { try await Task.sleep(for: walk.restAfter) } catch { return }
            guard !Task.isCancelled else { return }
            apply(PaperLight.stage(allowed: true, quietFor: PaperLight.resumeDelay + walk.restAfter, restAfter: walk.restAfter))
        }
        .onChange(of: activity.isBusy) { _, busy in
            if busy { PaperLight.walkEndsAt = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func apply(_ stage: PaperLight.Stage) {
        switch stage {
        case .hidden:
            phase.pause(at: .now)
            isAnimating = false
            withAnimation(.easeOut(duration: PaperLight.fadeOutDuration)) { isShown = false }
        case .animating:
            phase.resume(at: .now)
            isAnimating = true
            withAnimation(.easeInOut(duration: PaperLight.fadeInDuration)) { isShown = true }
        case .resting:
            // Congela no instante atual: o quadro parado é o mesmo que o último do relógio.
            phase.pause(at: .now)
            isAnimating = false
            // Aparece já parada, sem os 1,6 s de entrada: a variação é de 3 % e quem já a viu andar não perde nada.
            if !isShown { isShown = true }
        }
    }
}

/// O quadro da luz. Andando, o relógio entrega o tempo; descansando, o mesmo relógio fica pausado e o filtro desenha o tempo congelado.
private struct PaperLightFrame: View {
    let phase: PaperLight.Phase
    let isAnimating: Bool
    let tone: Color

    var body: some View {
        // Um ramo só: trocar de ramo ao descansar recriaria o retângulo com o filtro (e podia piscar). Pausada, a linha do tempo
        // não agenda quadros, e `phase.seconds` ignora a data e devolve o acumulado.
        TimelineView(.animation(minimumInterval: 1 / PaperLight.framesPerSecond, paused: !isAnimating)) { timeline in
            light(seconds: phase.seconds(at: timeline.date))
        }
    }

    private func light(seconds: TimeInterval) -> some View {
        Rectangle()
            .fill(.black)
            .colorEffect(
                ShaderLibrary.default.muralPaperLight(
                    .float(Float(max(0, seconds))), .float(PaperLight.maximumStrength), .color(tone)))
    }
}
