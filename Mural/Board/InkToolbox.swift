import AppKit
import MuralKit
import Observation
import SwiftUI

/// A espessura escolhida no menu Desenhar. A largura de verdade depende da ferramenta (`width(for:)`).
enum InkWidthLevel: String, CaseIterable, Identifiable, Sendable {
    case fine
    case medium
    case thick

    var id: Self { self }

    var title: String {
        switch self {
        case .fine: "Fina"
        case .medium: "Média"
        case .thick: "Grossa"
        }
    }

    /// A largura desta espessura para a ferramenta, em pontos do mural. A faixa útil de cada ferramenta vai de 0 a uma vez e meia
    /// a largura padrão dela, dividida em três: fina é 1/3 da faixa, média 2/3 (a própria largura padrão) e grossa a faixa
    /// inteira. Lápis 1, 2 e 3; marcador 3, 6 e 9; marca-texto 8, 16 e 24.
    func width(for tool: InkTool) -> Double {
        let step: Double =
            switch self {
            case .fine: 1
            case .medium: 2
            case .thick: 3
            }
        return tool.defaultWidth * 1.5 * step / 3
    }
}

/// Uma cor com nome, para o menu.
struct InkSwatch: Identifiable, Hashable, Sendable {
    let name: String
    let color: InkColor

    var id: String { color.hex }

    /// O que o VoiceOver lê: o nome das cores fixas e “Cor personalizada” para as escolhidas em “Outra Cor…”, em vez do código
    /// (`#FF8000`), que só faz sentido para quem vê a bolinha.
    var accessibilityName: String {
        InkPalette.contains(color) ? name : InkWording.customColor
    }
}

/// As cores fixas do menu Desenhar e as que a pessoa escolheu por último em "Outra Cor…".
enum InkPalette {
    static let swatches: [InkSwatch] = [
        InkSwatch(name: "Preto", color: .black),
        InkSwatch(name: "Cinza", color: InkColor(red: 0x8E, green: 0x8E, blue: 0x93)),
        InkSwatch(name: "Branco", color: InkColor(red: 0xFF, green: 0xFF, blue: 0xFF)),
        InkSwatch(name: "Vermelho", color: InkColor(red: 0xE5, green: 0x39, blue: 0x35)),
        InkSwatch(name: "Laranja", color: InkColor(red: 0xFF, green: 0x95, blue: 0x00)),
        InkSwatch(name: "Amarelo", color: InkColor(red: 0xFF, green: 0xD6, blue: 0x0A)),
        InkSwatch(name: "Verde", color: InkColor(red: 0x34, green: 0xC7, blue: 0x59)),
        InkSwatch(name: "Azul-Petróleo", color: InkColor(red: 0x00, green: 0x7C, blue: 0x89)),
        InkSwatch(name: "Azul", color: InkColor(red: 0x00, green: 0x7A, blue: 0xFF)),
        InkSwatch(name: "Roxo", color: InkColor(red: 0xAF, green: 0x52, blue: 0xDE)),
        InkSwatch(name: "Rosa", color: InkColor(red: 0xFF, green: 0x2D, blue: 0x78)),
        InkSwatch(name: "Marrom", color: InkColor(red: 0x8B, green: 0x5A, blue: 0x2B)),
    ]

    /// Quantas cores de "Outra Cor…" o menu lembra.
    static let maximumRecents = 5

    static func contains(_ color: InkColor) -> Bool {
        swatches.contains { $0.color == color }
    }

    /// Uma bolinha da cor, para o item do menu. A imagem não é modelo (`isTemplate` falso): o menu a mostra com a cor dela, e
    /// não pintada da cor do texto. Fica guardada por cor: o menu é refeito a cada mudança de estado.
    static func swatchImage(for color: InkColor) -> NSImage {
        if let cached = swatchImages[color] { return cached }
        let side: CGFloat = 12
        // `@Sendable`: o AppKit pode desenhar a imagem fora do ator principal, e a closure só usa a cor copiada.
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { @Sendable rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            NSColor(
                srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255, blue: CGFloat(color.blue) / 255,
                alpha: 1
            ).setFill()
            circle.fill()
            // O contorno deixa o branco visível no menu claro e o preto no escuro.
            NSColor.separatorColor.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        image.isTemplate = false
        swatchImages[color] = image
        return image
    }

    private static var swatchImages: [InkColor: NSImage] = [:]
}

extension InkColor {
    /// A cor escolhida no seletor do sistema, em sRGB e opaca (o traço guarda a opacidade da ferramenta, não a da cor).
    /// `nil` se a cor não tem como virar sRGB (um padrão, por exemplo).
    init?(_ color: Color) {
        self.init(nsColor: NSColor(color))
    }

    /// O texto que o menu e a dica do painel mostram para uma cor sem nome: o código dela, sem a opacidade (`#RRGGBB`).
    var displayHex: String { String(hex.prefix(7)) }
}

/// As ferramentas de desenho de uma janela: qual está ativa, a cor e a espessura.
///
/// A ferramenta ativa é da janela e começa desligada em cada uma. A cor, a espessura, a última ferramenta e as cores recentes
/// ficam nas preferências do app (`UserDefaults`, como o `@AppStorage`, que não funciona fora de uma view): uma janela nova
/// começa com o que a pessoa usou por último.
@Observable
final class InkToolbox {
    /// O que o ponteiro faz no mural: desenha com uma ferramenta, desenha uma forma ou apaga traços. A forma usa o estilo da
    /// última ferramenta de desenho (`lastTool`): uma seta de marca-texto é larga e translúcida como ele.
    enum Mode: Equatable {
        case draw(InkTool)
        case shape(InkShapes.Kind)
        case erase
        /// Ligar Cartões: o arrasto de um cartão a outro cria uma ligação entre eles (`ConnectorInputLayer`), sem traço de tinta.
        case connect
    }

    /// As chaves das preferências.
    enum Key {
        static let lastTool = "inkLastTool"
        static let color = "inkColor"
        static let widthLevel = "inkWidthLevel"
        static let recentColors = "inkRecentColors"
    }

    /// A ferramenta ativa; `nil` com nenhuma (o mural volta a abrir e arrastar cartões).
    private(set) var mode: Mode?
    private(set) var color: InkColor
    private(set) var widthLevel: InkWidthLevel
    /// A última ferramenta de desenho escolhida, lembrada entre janelas: é a que a barra de ferramentas retoma.
    private(set) var lastTool: InkTool
    /// As últimas cores de "Outra Cor…", a mais recente primeiro; as cores fixas não entram.
    private(set) var recentColors: [InkColor]
    /// A confirmação de "Limpar Desenhos…" aberta.
    var isConfirmingClear = false
    /// Se a ativação de agora ainda traz o lembrete de manter o botão pressionado (as primeiras, `InkHowToHint`). Contado aqui,
    /// no instante em que uma ferramenta liga a partir de nenhuma: a view do aviso é recriada ao trocar de aba ou remontar a
    /// janela, e contar nela gastaria lembretes sem uma ativação nova.
    private(set) var showsHowToHint = false

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        color = defaults.string(forKey: Key.color).flatMap(InkColor.init(hex:)) ?? .black
        widthLevel = defaults.string(forKey: Key.widthLevel).flatMap(InkWidthLevel.init(rawValue:)) ?? .medium
        lastTool = defaults.string(forKey: Key.lastTool).flatMap(InkTool.init(rawValue:)) ?? .pen
        let recents = (defaults.stringArray(forKey: Key.recentColors) ?? []).compactMap(InkColor.init(hex:))
        recentColors = Array(recents.filter { !InkPalette.contains($0) }.prefix(InkPalette.maximumRecents))
    }

    var isActive: Bool { mode != nil }

    /// A ferramenta de desenho ativa; `nil` com o apagador ou com nenhuma.
    var tool: InkTool? {
        if case .draw(let tool) = mode { return tool }
        return nil
    }

    var isErasing: Bool { mode == .erase }

    var isConnecting: Bool { mode == .connect }

    /// A forma ativa; `nil` fora das formas.
    var shape: InkShapes.Kind? {
        if case .shape(let kind) = mode { return kind }
        return nil
    }

    /// A ferramenta que dá o estilo ao traço de agora: a ativa ou, numa forma, a última ferramenta de desenho.
    var strokeTool: InkTool { tool ?? lastTool }

    /// A largura do traço da ferramenta ativa (ou da última), em pontos do mural.
    var width: Double { widthLevel.width(for: strokeTool) }

    /// O alcance do apagador além da linha do traço, em pontos da tela: metade da espessura escolhida, na escala do marcador
    /// (3, 6 ou 9 pontos), mais 4 pontos.
    var eraserReach: Double { widthLevel.width(for: .marker) / 2 + 4 }

    func select(_ tool: InkTool) {
        let previous = mode
        mode = .draw(tool)
        lastTool = tool
        defaults.set(tool.rawValue, forKey: Key.lastTool)
        noteActivation(after: previous)
    }

    func select(_ shape: InkShapes.Kind) {
        let previous = mode
        mode = .shape(shape)
        noteActivation(after: previous)
    }

    func selectEraser() {
        let previous = mode
        mode = .erase
        noteActivation(after: previous)
    }

    func selectConnect() {
        let previous = mode
        mode = .connect
        noteActivation(after: previous)
    }

    /// Só a passagem de nenhuma ferramenta para uma conta como ativação; trocar de ferramenta não gasta o lembrete.
    private func noteActivation(after previous: Mode?) {
        guard previous == nil else { return }
        showsHowToHint = InkHowToHint.registerActivation(in: defaults)
    }

    func deactivate() {
        guard mode != nil else { return }
        mode = nil
    }

    /// Troca a cor do traço. Uma cor fora das fixas (vinda de "Outra Cor…") vai para o começo das recentes, a não ser que
    /// `remembersRecent` seja falso: o painel de cores do sistema avisa a cada ponto do arrasto, e só a cor onde a pessoa
    /// parou deve entrar nas recentes (`rememberRecent(_:)`).
    func choose(_ color: InkColor, remembersRecent: Bool = true) {
        self.color = color
        defaults.set(color.hex, forKey: Key.color)
        if remembersRecent { rememberRecent(color) }
    }

    /// Põe a cor no começo das recentes. As cores fixas não entram.
    func rememberRecent(_ color: InkColor) {
        guard !InkPalette.contains(color) else { return }
        var recents = recentColors.filter { $0 != color }
        recents.insert(color, at: 0)
        recentColors = Array(recents.prefix(InkPalette.maximumRecents))
        defaults.set(recentColors.map(\.hex), forKey: Key.recentColors)
    }

    func setWidthLevel(_ level: InkWidthLevel) {
        widthLevel = level
        defaults.set(level.rawValue, forKey: Key.widthLevel)
    }
}

extension InkTool {
    /// O nome no menu Desenhar.
    var menuTitle: String {
        switch self {
        case .pen: "Lápis"
        case .marker: "Marcador"
        case .highlighter: "Marca-texto"
        }
    }

    /// A tecla que escolhe a ferramenta, sem modificador, com o mural em foco.
    var shortcutKey: Character {
        switch self {
        case .pen: "p"
        case .marker: "m"
        case .highlighter: "h"
        }
    }

    /// O símbolo do menu Desenhar e do painel.
    var systemImage: String {
        switch self {
        case .pen: "pencil.tip"
        case .marker: "paintbrush.pointed"
        case .highlighter: "highlighter"
        }
    }
}

extension InkShapes.Kind {
    /// O nome no menu Desenhar e no painel.
    var menuTitle: String {
        switch self {
        case .line: "Linha"
        case .arrow: "Seta"
        case .rectangle: "Retângulo"
        case .ellipse: "Elipse"
        case .curve: "Curva"
        }
    }

    /// A tecla que escolhe a forma, sem modificador, com o mural em foco. Não repete as das ferramentas (P, M, H, E).
    var shortcutKey: Character {
        switch self {
        case .line: "l"
        case .arrow: "s"
        case .rectangle: "r"
        case .ellipse: "o"
        case .curve: "b"
        }
    }

    var systemImage: String {
        switch self {
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .curve: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }

    /// Como desenhar, para a dica do menu e do painel: o que o arrasto faz e o que o Shift trava.
    var hint: String {
        switch self {
        case .line, .arrow: "Arraste de uma ponta à outra; com Shift, em ângulos de 45°"
        case .rectangle: "Arraste de um canto ao oposto; com Shift, quadrado"
        case .ellipse: "Arraste de um canto ao oposto; com Shift, círculo"
        case .curve: "Arraste do começo ao fim passando pelo ponto mais alto da curva"
        }
    }
}

/// Os textos do desenho que o menu Desenhar, o painel da barra lateral e o VoiceOver compartilham.
enum InkWording {
    static let eraser = "Apagador"
    static let noTool = "Nenhuma Ferramenta"
    /// O nome da mesma escolha no painel da barra lateral, onde o ícone é o ponteiro.
    static let cursor = "Cursor"
    static let customColor = "Cor personalizada"
    /// A tecla do apagador, sem modificador, com o mural em foco (as das ferramentas ficam em `InkTool.shortcutKey`).
    static let eraserKey: Character = "e"
    /// Como a dica mostra a tecla que desliga a ferramenta.
    static let noToolKeyName = "Esc"
    /// A ferramenta que liga dois cartões com uma seta que acompanha os cartões; tecla C, sem modificador, como as formas.
    static let connect = "Ligar Cartões"
    static let connectKey: Character = "c"
    static let connectSystemImage = "rectangle.connected.to.line.below"
    static let connectHint = "Arraste de um cartão até outro"

    /// O que Ligar Cartões faz, em uma frase, para o painel.
    static let connectSummary = "Liga dois cartões com uma seta."
    /// Fim das instruções de quem desenha: como sair da ferramenta.
    static let escapeHint = "Esc sai da ferramenta."

    /// A instrução do painel Desenhar, que muda com a ferramenta. Clicar no botão da ferramenta não desenha nada: é preciso
    /// manter o botão pressionado e arrastar no mural, e foi isso que as pessoas não perceberam.
    static func instruction(for mode: InkToolbox.Mode?) -> String {
        switch mode {
        case nil: "Escolha uma ferramenta abaixo ou tecle P, M, H ou E."
        case .draw: "Mantenha o botão pressionado e arraste no mural. Solte para terminar. \(escapeHint)"
        case .erase: "Mantenha o botão pressionado e arraste sobre os traços para apagá-los. \(escapeHint)"
        case .shape(let kind): "\(kind.hint). \(escapeHint)"
        case .connect: "Arraste de um cartão até outro. \(escapeHint)"
        }
    }

    /// O nome da ferramenta ligada, para o aviso no mural.
    static func toolName(for mode: InkToolbox.Mode) -> String {
        switch mode {
        case .draw(let tool): tool.menuTitle
        case .shape(let kind): kind.menuTitle
        case .erase: eraser
        case .connect: connect
        }
    }

    static let howToSuffix = "mantenha pressionado e arraste"

    /// O aviso pequeno sobre o mural com uma ferramenta ligada: “Lápis · Esc sai”. Nas primeiras ativações lembra também de
    /// manter o botão pressionado. `pending` é o ponto de entrada para o texto de uma forma já começada (a frente das formas
    /// o preenche); vazio, nada é acrescentado.
    static func statusHint(for mode: InkToolbox.Mode, showsHowTo: Bool, pending: String? = nil) -> String {
        var parts = [toolName(for: mode), "Esc sai"]
        if let pending, !pending.isEmpty { parts.append(pending) }
        if showsHowTo { parts.append(howToSuffix) }
        return parts.joined(separator: " · ")
    }

    /// A dica com a tecla: “Lápis (P)”, “Nenhuma Ferramenta (Esc)”.
    static func help(_ title: String, key: String) -> String {
        "\(title) (\(key))"
    }

    /// O valor de acessibilidade do mural: quantos traços de tinta ele tem. Vazio sem tinta: o VoiceOver não lê “0 traços” em
    /// todo mural que nunca teve desenho.
    static func strokeCount(_ count: Int) -> String {
        switch count {
        case 0: ""
        case 1: "1 traço"
        default: "\(count) traços"
        }
    }

    /// O aviso falado ao ligar, trocar ou desligar a ferramenta: o ponteiro muda de papel sem nada na tela dizer isso.
    static func announcement(for mode: InkToolbox.Mode?) -> String {
        switch mode {
        case .draw(let tool): "\(tool.menuTitle) ligado"
        case .shape(let kind): "\(kind.menuTitle) \(kind == .rectangle ? "ligado" : "ligada")"
        case .erase: "\(eraser) ligado"
        case .connect: "Ferramenta \(connect) ligada"
        case nil: "Ferramenta de desenho desligada"
        }
    }
}

/// Quantas vezes o aviso ainda lembra de manter o botão pressionado: só nas primeiras ativações de uma ferramenta.
nonisolated enum InkHowToHint {
    static let defaultsKey = "inkHowToHintCount"
    static let limit = 5

    /// Conta uma ativação e diz se o lembrete aparece nela. O contador para de subir no limite.
    @discardableResult
    static func registerActivation(in defaults: UserDefaults = .standard) -> Bool {
        let count = defaults.integer(forKey: defaultsKey)
        guard count < limit else { return false }
        defaults.set(count + 1, forKey: defaultsKey)
        return true
    }
}
