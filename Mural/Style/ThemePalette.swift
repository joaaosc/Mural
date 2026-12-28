import AppKit
import Observation
import SwiftUI

/// As paletas de cor do app, escolhidas nos Ajustes. Cada uma define os fundos (mural, página) e o papel dos cartões,
/// com variante clara, escura e de alto contraste: claro e escuro continuam seguindo o sistema.
///
/// As quatro primeiras foram desenhadas à mão; as outras saem de uma receita (`PaletteRecipe`), que só escolhe matiz,
/// saturação e profundidade. A última, `custom`, é a mesma receita com os três números escolhidos pela pessoa (guardados
/// no `ThemeStore`, e não aqui). O `rawValue` vai para as preferências e para o estado de cada mural: nunca mude um nome.
enum ThemePalette: String, CaseIterable, Identifiable, Sendable {
    /// Os cinzas de sempre.
    case neutral
    /// Areia e linho; no escuro, grafite com um toque âmbar.
    case warm
    /// Azul-gelo; no escuro, grafite azulado.
    case cool
    /// Sálvia; no escuro, musgo.
    case sage
    case lavender
    case rose
    case peach
    case mint
    case sky
    case navy
    case olive
    case terracotta
    case graphite
    case plum
    /// O tema próprio: um só por app, com a receita escolhida pela pessoa (`ThemeStore.customRecipe`).
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neutral: String(localized: "Neutro", comment: "Nome de um tema de cor do mural")
        case .warm: String(localized: "Quente", comment: "Nome de um tema de cor do mural")
        case .cool: String(localized: "Frio", comment: "Nome de um tema de cor do mural")
        case .sage: String(localized: "Verde", comment: "Nome de um tema de cor do mural")
        case .lavender: String(localized: "Lavanda", comment: "Nome de um tema de cor do mural")
        case .rose: String(localized: "Rosa", comment: "Nome de um tema de cor do mural")
        case .peach: String(localized: "Pêssego", comment: "Nome de um tema de cor do mural")
        case .mint: String(localized: "Menta", comment: "Nome de um tema de cor do mural")
        case .sky: String(localized: "Céu", comment: "Nome de um tema de cor do mural")
        case .navy: String(localized: "Marinho", comment: "Nome de um tema de cor do mural")
        case .olive: String(localized: "Oliva", comment: "Nome de um tema de cor do mural")
        case .terracotta: String(localized: "Terracota", comment: "Nome de um tema de cor do mural")
        case .graphite: String(localized: "Grafite", comment: "Nome de um tema de cor do mural")
        case .plum: String(localized: "Ameixa", comment: "Nome de um tema de cor do mural")
        case .custom: String(localized: "Personalizado", comment: "Nome do tema de cor próprio, escolhido pela pessoa")
        }
    }

    /// A receita das paletas geradas; `nil` nas quatro desenhadas à mão. Matiz em graus, saturação HSL do mural no claro
    /// e profundidade (o quanto o mural escurece), as duas de 0 a 1. A do tema próprio é a que a pessoa escolheu, e
    /// ler daqui registra a dependência no `ThemeStore` (que é `@Observable`): quem lê no `body` refaz ao mudar.
    var recipe: PaletteRecipe? {
        self == .custom ? ThemeStore.shared.customRecipe : fixedRecipe
    }

    /// A receita fixa das dez geradas de fábrica; `nil` nas desenhadas à mão e no tema próprio, cuja receita muda.
    private var fixedRecipe: PaletteRecipe? {
        switch self {
        case .neutral, .warm, .cool, .sage, .custom: nil
        case .lavender: PaletteRecipe(hue: 265, saturation: 0.35, depth: 0.2)
        case .rose: PaletteRecipe(hue: 345, saturation: 0.40, depth: 0.1)
        case .peach: PaletteRecipe(hue: 25, saturation: 0.55)
        case .mint: PaletteRecipe(hue: 155, saturation: 0.35)
        case .sky: PaletteRecipe(hue: 205, saturation: 0.50)
        case .navy: PaletteRecipe(hue: 222, saturation: 0.45, depth: 1)
        case .olive: PaletteRecipe(hue: 70, saturation: 0.30, depth: 0.6)
        case .terracotta: PaletteRecipe(hue: 14, saturation: 0.45, depth: 0.7)
        case .graphite: PaletteRecipe(hue: 215, saturation: 0.08, depth: 0.8)
        case .plum: PaletteRecipe(hue: 305, saturation: 0.28, depth: 0.7)
        }
    }

    /// O quanto a paleta é colorida, de 0 (cinza) a 1. Nas geradas, vem da saturação da receita (0,5 já conta como cheia);
    /// nas desenhadas à mão, o neutro é 0 e as outras três, 0,6, o que mantém nelas a cobertura de antes (0,42).
    var colorfulness: Double {
        if let recipe { return min(1, recipe.saturation / 0.5) }
        return self == .neutral ? 0 : 0.6
    }

    /// Quanto da cor do mural cobre o material da janela: sobe com a cor da paleta, de 0,3 no cinza até 0,5 na mais
    /// saturada, para o matiz aparecer através do vidro. Continua abaixo da barra lateral, que é bem mais encorpada.
    var boardTint: Double {
        0.3 + 0.2 * colorfulness
    }

    /// Onde, de 0 (topo) a 1 (pé), o gradiente do mural chega ao tom fundo. Nas geradas, quanto mais coloridas, mais cedo
    /// (até 0,75); as quatro desenhadas à mão ficam em 1, a parada de antes das paletas novas.
    var gradientDeepStop: Double {
        recipe == nil ? 1 : 1 - 0.25 * colorfulness
    }

    /// As cores de uma paleta, já dinâmicas (claro, escuro e alto contraste).
    struct Colors: Sendable {
        /// Fundo do mural e das coleções.
        let canvas: Color
        /// Tom mais fundo do mural, para o gradiente do fundo.
        let canvasDeep: Color
        /// Fundo das telas de detalhe e da barra lateral.
        let page: Color
        /// Papel dos cartões de texto.
        let paper: Color
        /// Folha de trás da pasta: entre o papel e o mural, opaca.
        let paperBack: Color
    }

    var colors: Colors { self == .custom ? ThemeStore.shared.customColors : Self.colorsByPalette[self] ?? Self.colors(from: fixedToneSet) }

    /// Os tons da paleta numa aparência, em sRGB: a mesma conta que as cores dinâmicas fazem, sem passar pelo AppKit.
    func tones(_ appearance: PaletteAppearance) -> PaletteTones {
        (self == .custom ? ThemeStore.shared.customToneSet : Self.toneSets[self] ?? fixedToneSet).tones(appearance)
    }

    /// As paletas de receita fixa: todas menos o tema próprio, que muda em uso e por isso não entra nas tabelas abaixo
    /// (o `ThemeStore` refaz os tons e as cores dele a cada receita).
    private static let fixedPalettes = allCases.filter { $0 != .custom }

    /// Os tons de uma paleta de receita fixa ou desenhada à mão; as tabelas abaixo guardam o resultado, e a consulta cai
    /// aqui (mesma conta) se a paleta não estiver nelas, em vez de falhar.
    private var fixedToneSet: PaletteToneSet { fixedRecipe?.toneSet ?? handmadeToneSet }

    /// Os tons são calculados uma vez por paleta (a receita faz uma busca por tom), e as cores dinâmicas, montadas a
    /// partir deles: `NSColor` dinâmico resolve claro, escuro e alto contraste na hora de desenhar.
    private static let toneSets: [ThemePalette: PaletteToneSet] = Dictionary(
        uniqueKeysWithValues: fixedPalettes.map { ($0, $0.fixedToneSet) })

    private static let colorsByPalette: [ThemePalette: Colors] = Dictionary(
        uniqueKeysWithValues: fixedPalettes.map { ($0, Self.colors(from: toneSets[$0] ?? $0.fixedToneSet)) })

    /// As cores dinâmicas de um conjunto de tons.
    static func colors(from set: PaletteToneSet) -> Colors {
        let color = { (role: KeyPath<PaletteTones, PaletteRGB>) in Self.dynamic(set, role) }
        return Colors(
            canvas: color(\.canvas), canvasDeep: color(\.canvasDeep), page: color(\.page),
            paper: color(\.paper), paperBack: color(\.paperBack))
    }

    /// As quatro desenhadas à mão. O mural claro e o papel escuro foram afinados para o papel ficar ao menos 1,3:1 sobre o
    /// mural (ver `PaletteRecipe`), como nas geradas.
    private var handmadeToneSet: PaletteToneSet {
        switch self {
        case .warm:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.888, 0.858, 0.808), canvasDeep: PaletteRGB(0.843, 0.808, 0.748),
                    page: PaletteRGB(0.962, 0.945, 0.915), paper: PaletteRGB(0.995, 0.985, 0.965),
                    paperBack: PaletteRGB(0.980, 0.968, 0.945)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.180, 0.165, 0.150), canvasDeep: PaletteRGB(0.140, 0.128, 0.115),
                    page: PaletteRGB(0.150, 0.138, 0.125), paper: PaletteRGB(0.260, 0.242, 0.222),
                    paperBack: PaletteRGB(0.240, 0.224, 0.206)))
        case .cool:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.838, 0.868, 0.908), canvasDeep: PaletteRGB(0.783, 0.823, 0.878),
                    page: PaletteRGB(0.935, 0.950, 0.970), paper: PaletteRGB(0.985, 0.990, 1.000),
                    paperBack: PaletteRGB(0.965, 0.975, 0.990)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.150, 0.165, 0.195), canvasDeep: PaletteRGB(0.110, 0.122, 0.150),
                    page: PaletteRGB(0.125, 0.138, 0.165), paper: PaletteRGB(0.227, 0.242, 0.277),
                    paperBack: PaletteRGB(0.212, 0.226, 0.258)))
        case .sage:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.844, 0.877, 0.844), canvasDeep: PaletteRGB(0.792, 0.832, 0.792),
                    page: PaletteRGB(0.940, 0.958, 0.940), paper: PaletteRGB(0.990, 0.995, 0.985),
                    paperBack: PaletteRGB(0.970, 0.980, 0.965)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.145, 0.170, 0.150), canvasDeep: PaletteRGB(0.105, 0.128, 0.110),
                    page: PaletteRGB(0.122, 0.142, 0.126), paper: PaletteRGB(0.219, 0.249, 0.226),
                    paperBack: PaletteRGB(0.202, 0.230, 0.208)))
        default:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.867, 0.874, 0.886), canvasDeep: PaletteRGB(0.830, 0.838, 0.852),
                    page: PaletteRGB(0.957, 0.965, 0.976), paper: PaletteRGB(1, 1, 1),
                    paperBack: PaletteRGB(0.984, 0.985, 0.987)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.118, 0.122, 0.133), canvasDeep: PaletteRGB(0.092, 0.096, 0.106),
                    page: PaletteRGB(0.090, 0.094, 0.102), paper: PaletteRGB(0.203, 0.207, 0.219),
                    paperBack: PaletteRGB(0.191, 0.195, 0.207)))
        }
    }

    /// Uma cor que o AppKit resolve na aparência de quem desenha. As quatro variantes são calculadas uma vez, aqui; a
    /// resolução só escolhe uma delas.
    private static func dynamic(_ set: PaletteToneSet, _ role: KeyPath<PaletteTones, PaletteRGB>) -> Color {
        func nsColor(_ appearance: PaletteAppearance) -> NSColor {
            let rgb = set.tones(appearance)[keyPath: role]
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
        let light = nsColor(.light)
        let dark = nsColor(.dark)
        let lightHighContrast = nsColor(.lightHighContrast)
        let darkHighContrast = nsColor(.darkHighContrast)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                return switch match {
                case .darkAqua: dark
                case .accessibilityHighContrastAqua: lightHighContrast
                case .accessibilityHighContrastDarkAqua: darkHighContrast
                default: light
                }
            })
    }
}

/// As paletas do app: a padrão, escolhida nos Ajustes e gravada nas preferências, e a ativa, a que as cores seguem. A
/// ativa é a padrão, a não ser que o mural da frente tenha tema próprio (guardado no estado de visualização dele, e não
/// aqui). Como `Theme` lê daqui, toda view que usa as cores do tema no `body` passa a depender da paleta ativa e é
/// redesenhada quando ela muda.
///
/// Nos testes, de interface ou de unidade, as preferências são as de um conjunto próprio: não mexem nas do app, e a paleta
/// escolhida neste Mac não muda o resultado deles.
@MainActor
@Observable
final class ThemeStore {
    static let shared: ThemeStore = {
        let store = ThemeStore()
        // Sair do app no meio de um ajuste do tema próprio não o perde. `queue: .main` garante a linha principal (com `nil`, o
        // bloco rodaria na thread de quem posta, e o `assumeIsolated` derrubaria o app se não fosse a principal); postado da
        // principal, o bloco roda na hora, antes de o app encerrar (medido). A loja vive enquanto o app, então o observador
        // nunca é removido.
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { store.persistPendingAdjustment() }
        }
        return store
    }()

    /// A chave das preferências.
    static let key = "themePalette"

    /// A paleta padrão do app (Ajustes). Vale para todo mural sem tema próprio.
    var defaultPalette: ThemePalette {
        didSet {
            guard defaultPalette != oldValue else { return }
            preferences.set(defaultPalette.rawValue, forKey: Self.key)
            refreshActivePalette()
        }
    }

    /// A paleta em uso agora: a do mural da frente, se ele tiver uma, ou a padrão. Não é gravada nas preferências.
    private(set) var palette: ThemePalette

    /// Tema próprio do mural da frente, já validado; `nil` quando ele segue o padrão ou não há mural.
    private var boardPalette: ThemePalette?

    /// Aplica o tema do mural que passou à frente. Um nome que o app não conhece (arquivo de outra versão) vale como
    /// "sem tema próprio"; sem mural na frente, passe `nil`.
    func activate(boardTheme name: String?) {
        boardPalette = name.flatMap(ThemePalette.init(rawValue:))
        refreshActivePalette()
    }

    private func refreshActivePalette() {
        let next = boardPalette ?? defaultPalette
        if palette != next { palette = next }
    }

    /// As cores da paleta atual.
    var colors: ThemePalette.Colors { palette == .custom ? customColors : palette.colors }

    /// As cores da paleta padrão selecionada (ignorando tema próprio de mural aberto), usadas na prévia ao vivo das boas-vindas.
    var defaultColors: ThemePalette.Colors { defaultPalette == .custom ? customColors : defaultPalette.colors }

    // MARK: Tema próprio

    /// A chave das preferências da receita do tema próprio: três números, `[matiz, saturação, profundidade]`.
    static let customRecipeKey = "themeCustomRecipe"

    /// A receita do tema próprio, a que as cores dele seguem agora. Enquanto a pessoa arrasta na roda de cor, o app a
    /// recebe ao vivo, num ritmo limitado (`scheduleCustomRecipe`, sem gravar enquanto o ponteiro arrasta); soltar grava na
    /// hora (`finishCustomRecipe`). A marca da receita gravada (`customCoverMark`) é a que vai no nome da capa.
    private(set) var customRecipe: PaletteRecipe

    /// A marca, só de letras, da receita já gravada (`PaletteRecipe.coverMark`). Muda só ao gravar, e não a cada passo da
    /// prévia: as capas não são refeitas enquanto a pessoa ainda está arrastando.
    private(set) var customCoverMark: String

    /// Os tons do tema próprio na receita de agora, refeitos quando a receita muda.
    var customToneSet: PaletteToneSet { customTheme.toneSet }

    /// As cores dinâmicas do tema próprio na receita de agora, refeitas quando a receita muda.
    var customColors: ThemePalette.Colors { customTheme.colors }

    /// Só a última receita fica pronta: os tons custam uma busca por tom (10 cores), e a prévia pede a mesma receita
    /// muitas vezes por quadro. Fora da Observação de propósito; quem a invalida é a leitura de `customRecipe`.
    @ObservationIgnored private var customCache: (recipe: PaletteRecipe, toneSet: PaletteToneSet, colors: ThemePalette.Colors)?

    private var customTheme: (toneSet: PaletteToneSet, colors: ThemePalette.Colors) {
        let recipe = customRecipe
        if let customCache, customCache.recipe == recipe { return (customCache.toneSet, customCache.colors) }
        let toneSet = recipe.toneSet
        let colors = ThemePalette.colors(from: toneSet)
        customCache = (recipe, toneSet, colors)
        return (toneSet, colors)
    }

    /// Mostra a receita no app (as views que leem as cores do tema próprio se refazem), sem gravar. Os números saem
    /// ajustados às faixas do tema próprio.
    func previewCustomRecipe(_ recipe: PaletteRecipe) {
        let next = recipe.normalizedForCustomTheme
        if customRecipe != next { customRecipe = next }
    }

    /// Mostra e grava a receita nas preferências, e já atualiza a marca da capa (refaz as capas dos murais que usam o
    /// tema próprio). Para quem não tem o que esperar; o editor usa `finishCustomRecipe`, que adia a marca.
    func commitCustomRecipe(_ recipe: PaletteRecipe) {
        // Um ajuste do editor ainda à espera chegaria depois e passaria por cima desta receita.
        cancelPendingAdjustment()
        previewCustomRecipe(recipe)
        preferences.set(customRecipe.storedValues, forKey: Self.customRecipeKey)
        persistedRecipe = customRecipe
        flushCustomCoverMark()
    }

    // MARK: Ajuste ao vivo (o editor do tema próprio)

    /// A receita que está nas preferências (ou a de partida, se nada foi gravado). Serve para não regravar o que não mudou.
    @ObservationIgnored private var persistedRecipe: PaletteRecipe

    /// O intervalo mínimo entre duas aplicações da receita do editor (o ritmo do ajuste ao vivo), quanto sem mudança até um
    /// ajuste sem ponteiro ser gravado e quanto sem ajuste até as capas serem refeitas. São parâmetros para o teste não
    /// esperar segundos de relógio.
    @ObservationIgnored private let applyDelay: Duration
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored private let coverDelay: Duration

    /// O intervalo em curso desde a última aplicação; enquanto existe, a receita nova espera em `waitingAdjustment`.
    @ObservationIgnored private var pendingApply: Task<Void, Never>?
    /// A receita mais nova que chegou durante o intervalo, e se o ponteiro ainda arrastava.
    @ObservationIgnored private var waitingAdjustment: (recipe: PaletteRecipe, isAdjusting: Bool)?
    /// A gravação de um ajuste sem ponteiro, à espera da pausa.
    @ObservationIgnored private var pendingPersist: Task<Void, Never>?
    @ObservationIgnored private var pendingCoverMark: Task<Void, Never>?

    /// O editor mudou o rascunho: o app recebe a receita ao vivo, no máximo uma vez a cada `applyDelay` (a primeira na hora;
    /// das que chegam durante o intervalo, só a mais nova, ao fim dele). Aplicar refaz as cores da janela inteira, e sem o
    /// limite um arrasto pediria isso a cada evento do ponteiro. Com o ponteiro ainda arrastando (`isAdjusting`) só mostra;
    /// sem ponteiro (setas, teclado, VoiceOver) não há "soltar", e a receita é gravada quando fica `settleDelay` sem mudar.
    func scheduleCustomRecipe(_ recipe: PaletteRecipe, isAdjusting: Bool) {
        guard pendingApply == nil else {
            waitingAdjustment = (recipe, isAdjusting)
            return
        }
        previewCustomRecipe(recipe)
        pendingPersist?.cancel()
        pendingPersist =
            isAdjusting
            ? nil
            : Task { [settleDelay] in
                do { try await Task.sleep(for: settleDelay) } catch { return }
                guard !Task.isCancelled else { return }
                pendingPersist = nil
                persistCustomRecipe(recipe)
            }
        pendingApply = Task { [applyDelay] in
            do { try await Task.sleep(for: applyDelay) } catch { return }
            guard !Task.isCancelled else { return }
            pendingApply = nil
            guard let waiting = waitingAdjustment else { return }
            waitingAdjustment = nil
            scheduleCustomRecipe(waiting.recipe, isAdjusting: waiting.isAdjusting)
        }
    }

    /// O ponteiro soltou (ou o editor fechou): mostra e grava na hora o que sobrou do arrasto. A marca da capa só muda
    /// depois de `coverDelay` sem novo ajuste, para uma rajada de ajustes refazer as capas uma vez.
    func finishCustomRecipe(_ recipe: PaletteRecipe) {
        cancelPendingAdjustment()
        persistCustomRecipe(recipe)
    }

    /// O app vai encerrar: o que o editor ainda não entregou ou não gravou (a receita à espera do intervalo, o ajuste sem
    /// ponteiro à espera da pausa, um arrasto em curso) é aplicado e gravado agora, senão se perderia.
    func persistPendingAdjustment() {
        let recipe = waitingAdjustment?.recipe ?? customRecipe
        cancelPendingAdjustment()
        persistCustomRecipe(recipe)
    }

    /// Esquece o que o editor ainda tinha a entregar: quem chama aplica a receita que vale.
    private func cancelPendingAdjustment() {
        pendingApply?.cancel()
        pendingApply = nil
        waitingAdjustment = nil
        pendingPersist?.cancel()
        pendingPersist = nil
    }

    /// Atualiza já a marca da capa, se uma troca ainda está esperando (ao fechar o editor).
    func flushCustomCoverMark() {
        pendingCoverMark?.cancel()
        pendingCoverMark = nil
        let mark = persistedRecipe.coverMark
        if customCoverMark != mark { customCoverMark = mark }
    }

    private func persistCustomRecipe(_ recipe: PaletteRecipe) {
        previewCustomRecipe(recipe)
        guard customRecipe != persistedRecipe else { return }
        preferences.set(customRecipe.storedValues, forKey: Self.customRecipeKey)
        persistedRecipe = customRecipe
        pendingCoverMark?.cancel()
        pendingCoverMark = Task { [coverDelay] in
            do { try await Task.sleep(for: coverDelay) } catch { return }
            guard !Task.isCancelled else { return }
            pendingCoverMark = nil
            flushCustomCoverMark()
        }
    }

    private let preferences: UserDefaults

    init(
        preferences: UserDefaults = ThemeStore.defaultPreferences(), applyDelay: Duration = .milliseconds(33),
        settleDelay: Duration = .milliseconds(120), coverDelay: Duration = .milliseconds(1500)
    ) {
        self.preferences = preferences
        self.applyDelay = applyDelay
        self.settleDelay = settleDelay
        self.coverDelay = coverDelay
        let stored = preferences.string(forKey: Self.key).flatMap(ThemePalette.init(rawValue:)) ?? .neutral
        defaultPalette = stored
        palette = stored
        let recipe = PaletteRecipe.custom(fromStored: preferences.object(forKey: Self.customRecipeKey))
        customRecipe = recipe
        persistedRecipe = recipe
        customCoverMark = recipe.coverMark
    }

    static func defaultPreferences() -> UserDefaults {
        let isTesting =
            LaunchConfiguration.usesIsolatedPreferences()
            || LaunchConfiguration.isTestHost
        guard isTesting else { return .standard }
        return UserDefaults(suiteName: "com.joaocosta.Mural.uitests") ?? .standard
    }
}

#if DEBUG
#Preview("Paletas") {
    VStack(alignment: .leading, spacing: 12) {
        ForEach(ThemePalette.allCases) { palette in
            HStack(spacing: 8) {
                Text(palette.title).frame(width: 60, alignment: .leading)
                ForEach(
                    [
                        palette.colors.canvas, palette.colors.canvasDeep, palette.colors.page, palette.colors.paper,
                        palette.colors.paperBack,
                    ],
                    id: \.self
                ) { color in
                    RoundedRectangle(cornerRadius: 6).fill(color).frame(width: 44, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                }
            }
        }
    }
    .padding(24)
}
#endif
