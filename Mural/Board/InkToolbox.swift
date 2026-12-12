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
        case .fine: String(localized: "Fina", comment: "Espessura do traço da tinta")
        case .medium:
            String(
                localized: "ink.strokeWidth.medium", defaultValue: "Média",
                comment: "Espessura média do traço da tinta")
        case .thick: String(localized: "Grossa", comment: "Espessura do traço da tinta")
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
        InkSwatch(name: String(localized: "Preto", comment: "Nome de uma cor da tinta"), color: .black),
        InkSwatch(
            name: String(localized: "Cinza", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0x8E, green: 0x8E, blue: 0x93)),
        InkSwatch(
            name: String(localized: "Branco", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xFF, green: 0xFF, blue: 0xFF)),
        InkSwatch(
            name: String(localized: "Vermelho", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xE5, green: 0x39, blue: 0x35)),
        InkSwatch(
            name: String(localized: "Laranja", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xFF, green: 0x95, blue: 0x00)),
        InkSwatch(
            name: String(localized: "Amarelo", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xFF, green: 0xD6, blue: 0x0A)),
        InkSwatch(
            name: String(localized: "Verde", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0x34, green: 0xC7, blue: 0x59)),
        InkSwatch(
            name: String(localized: "Azul-Petróleo", comment: "Nome de uma cor da tinta"),
            color: InkColor(red: 0x00, green: 0x7C, blue: 0x89)),
        InkSwatch(
            name: String(localized: "Azul", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0x00, green: 0x7A, blue: 0xFF)),
        InkSwatch(
            name: String(localized: "Roxo", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xAF, green: 0x52, blue: 0xDE)),
        InkSwatch(
            name: String(localized: "Rosa", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0xFF, green: 0x2D, blue: 0x78)),
        InkSwatch(
            name: String(localized: "Marrom", comment: "Nome de uma cor da tinta"), color: InkColor(red: 0x8B, green: 0x5A, blue: 0x2B)),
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

/// Uma forma recém-desenhada, ainda ajustável pelas alças (`InkShapes.Draft`), com o estilo copiado no instante em que foi
/// solta: mudar a cor ou a espessura depois vale para a próxima forma.
struct PendingInkShape: Equatable, Identifiable {
    /// O identificador do traço que ela vira ao ser concluída (e o da entrada "Desenhar" que ela já tem no desfazer).
    let id: UUID
    var draft: InkShapes.Draft
    let color: InkColor
    let width: Double
    let tool: InkTool
    /// A forma foi solta com Shift: ao ser concluída a ferramenta continua ligada (`InkToolbox.concludePendingShape`).
    var keepsTool = false

    /// A ponta da seta cresce com a espessura, com um mínimo legível.
    static func arrowHeadLength(width: Double) -> Double { max(10, width * 4) }

    /// Os pontos do traço como a forma está agora, cada um dentro da área onde um traço pode ficar (a ponta da seta, o canto
    /// do quadrado e a barriga da curva saem das pontas e podem passar dela).
    var points: [BoardPoint] {
        draft.points(arrowHeadLength: Self.arrowHeadLength(width: width)).map { point in
            let clamped = InkInputLayer.clamped(CGPoint(x: point.x, y: point.y))
            return BoardPoint(x: clamped.x, y: clamped.y)
        }
    }

    /// O traço que a forma vira; `nil` se ela ficou pequena demais para ser uma forma.
    var stroke: InkStroke? {
        let points = points
        guard points.count > 1 else { return nil }
        return InkStroke(id: id, points: points, width: width, color: color, tool: tool)
    }
}

/// As ferramentas de desenho de uma janela: qual está ativa, a cor e a espessura.
///
/// A ferramenta ativa é da janela e começa desligada em cada uma. A cor, a espessura, a última ferramenta e as cores recentes
/// ficam nas preferências do app (`UserDefaults`, como o `@AppStorage`, que não funciona fora de uma view): uma janela nova
/// começa com o que a pessoa usou por último.
///
/// A forma recém-desenhada fica aqui (`pendingShape`), e não na view do mural: abrir uma pasta tira a view de cena, e a forma
/// ainda precisa ser concluída no mural de onde saiu.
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
        static let letterShortcutsEnabled = "inkLetterShortcutsEnabled"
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
    /// A ferramenta que o fim de um gesto desligou sozinho (`finishGesture`); ligar a mesma de novo em seguida não gasta o
    /// lembrete (senão 5 traços seguidos com a mesma caneta o esgotam). Qualquer outro caminho a esquece.
    @ObservationIgnored private var autoDeactivated: Mode?
    /// A forma recém-desenhada, ainda nas alças; `nil` sem nenhuma. Muda a cada movimento de uma alça: só a prévia da camada
    /// de desenho a lê.
    private(set) var pendingShape: PendingInkShape?
    /// Se há uma forma nas alças. Só muda quando ela começa e quando é concluída ou apagada: é o que a janela, as teclas e o
    /// aviso observam, para arrastar uma alça não refazer esses corpos.
    private(set) var hasPendingShape = false
    /// Se Return ainda continua a forma nas alças (curva abaixo do teto de trechos). Como `hasPendingShape`, só muda no começo,
    /// no fim e ao cruzar o teto, para o aviso não ser refeito a cada passo de um arrasto.
    private(set) var canContinuePendingCurve = false
    /// A forma foi solta e está nas alças: a sessão põe a entrada "Desenhar" no desfazer já agora (`registerShapeCreation`).
    @ObservationIgnored var onBeginShape: ((UUID) -> Void)?
    /// A forma foi concluída: a sessão a grava no mural (`commitShape`).
    @ObservationIgnored var onCommitShape: ((InkStroke) -> Void)?
    /// A forma foi apagada antes de concluída (⌫ ou pequena demais): a sessão tira a entrada dela do desfazer.
    @ObservationIgnored var onDiscardShape: ((UUID) -> Void)?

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

    // Escolher ou desligar uma ferramenta conclui antes a forma nas alças: é o ponto único por onde passam o menu, as teclas,
    // o painel e quem desliga a ferramenta direto (abrir uma pasta, marcar cartões, perder a permissão).

    func select(_ tool: InkTool) {
        commitPendingShape()
        let previous = mode
        mode = .draw(tool)
        lastTool = tool
        defaults.set(tool.rawValue, forKey: Key.lastTool)
        noteActivation(after: previous)
    }

    func select(_ shape: InkShapes.Kind) {
        commitPendingShape()
        let previous = mode
        mode = .shape(shape)
        noteActivation(after: previous)
    }

    func selectEraser() {
        commitPendingShape()
        let previous = mode
        mode = .erase
        noteActivation(after: previous)
    }

    func selectConnect() {
        commitPendingShape()
        let previous = mode
        mode = .connect
        noteActivation(after: previous)
    }

    /// Só a passagem de nenhuma ferramenta para uma conta como ativação; trocar de ferramenta não gasta o lembrete.
    private func noteActivation(after previous: Mode?) {
        let isRepeat = previous == nil && mode == autoDeactivated
        autoDeactivated = nil
        guard previous == nil else { return }
        if isRepeat {
            showsHowToHint = false
            return
        }
        showsHowToHint = InkHowToHint.registerActivation(in: defaults)
    }

    func deactivate() {
        commitPendingShape()
        autoDeactivated = nil
        guard mode != nil else { return }
        mode = nil
    }

    /// O ponto único da regra "a ferramenta volta ao ponteiro": um gesto com efeito terminou (traço gravado, traços apagados,
    /// ligação criada). Sem Shift ao soltar, a ferramenta se desliga como no Esc; com Shift, fica para o próximo gesto. Gesto
    /// sem efeito (clique sem arrastar, traço recusado) não chama isto.
    func finishGesture(keepingTool: Bool) {
        guard !keepingTool else { return }
        let ended = mode
        deactivate()
        autoDeactivated = ended
    }

    /// Conclui a forma nas alças por uma ação da pessoa (Return, clique fora, Esc, teclado que saiu do mural). É o fim do gesto
    /// da forma: a ferramenta se desliga, a não ser que a forma tenha sido solta com Shift. Os caminhos de sistema (trocar de
    /// ferramenta, gravar, sair da aba) seguem em `commitPendingShape`, que não mexe na ferramenta.
    func concludePendingShape() {
        guard let shape = pendingShape else { return }
        commitPendingShape()
        finishGesture(keepingTool: shape.keepsTool)
    }

    // MARK: Forma nas alças

    /// A forma solta vai para as alças, com a cor, a espessura e o estilo de agora. Uma forma que ainda estivesse nas alças é
    /// concluída antes (o arrasto de uma forma nova já a conclui no começo; aqui é só a garantia).
    func beginPendingShape(_ draft: InkShapes.Draft, keepsTool: Bool = false) {
        commitPendingShape()
        let shape = PendingInkShape(
            id: UUID(), draft: draft, color: color, width: width, tool: strokeTool, keepsTool: keepsTool)
        pendingShape = shape
        hasPendingShape = true
        refreshCanContinue()
        onBeginShape?(shape.id)
    }

    /// Ajusta a forma nas alças. Só vale para a mesma forma (`id`) com os mesmos trechos: um arrasto que sobrou de uma forma já
    /// concluída, apagada ou continuada (Return com o botão ainda apertado) não mexe em nada, nem desfaz o trecho novo.
    func updatePendingShape(_ id: UUID, to draft: InkShapes.Draft) {
        guard let current = pendingShape, current.id == id, current.draft.pieceCount == draft.pieceCount,
            current.draft != draft
        else { return }
        pendingShape?.draft = draft
    }

    /// Continua a curva nas alças com um trecho novo a partir da ponta final (Return, `InkShapes.Draft.continued`). É a MESMA
    /// forma: o mesmo id, o mesmo estilo e a mesma entrada "Desenhar" no desfazer; `hasPendingShape` não muda, e quem só observa
    /// o começo e o fim da forma não é refeito.
    /// - Parameters:
    ///   - minimumLength: o menor comprimento do trecho novo, em pontos do mural.
    ///   - visible: a parte do mural à vista, onde a ponta nova deve nascer; `nil` sem medida.
    /// - Returns: `false`, sem mudar nada, sem curva nas alças ou no teto de trechos: aí Return conclui a forma.
    func continuePendingCurve(minimumLength: Double, visible: BoardRect?, fitting: BoardRect? = nil) -> Bool {
        let limits = BoardRect(
            x: InkInputLayer.minimumCoordinate, y: InkInputLayer.minimumCoordinate,
            width: InkInputLayer.maximumCoordinate - InkInputLayer.minimumCoordinate,
            height: InkInputLayer.maximumCoordinate - InkInputLayer.minimumCoordinate)
        guard
            let draft = pendingShape?.draft.continued(
                minimumLength: minimumLength, visible: visible, fitting: fitting, limits: limits)
        else { return false }
        pendingShape?.draft = draft
        refreshCanContinue()
        return true
    }

    private func refreshCanContinue() {
        let value = pendingShape.map { $0.draft.kind == .curve && $0.draft.pieceCount < InkShapes.maximumCurvePieces } ?? false
        if value != canContinuePendingCurve { canContinuePendingCurve = value }
    }

    /// Conclui a forma nas alças: ela vira um traço do mural. Sem forma, nada acontece; a forma sai daqui antes de ir para a
    /// sessão, para nada que a gravação dispare a conclua duas vezes. Pequena demais para ser forma, ela é apagada.
    func commitPendingShape() {
        guard let shape = pendingShape else { return }
        pendingShape = nil
        hasPendingShape = false
        refreshCanContinue()
        if let stroke = shape.stroke {
            onCommitShape?(stroke)
        } else {
            onDiscardShape?(shape.id)
        }
    }

    /// Apaga a forma nas alças sem gravar nada (⌫).
    func discardPendingShape() {
        guard let shape = pendingShape else { return }
        pendingShape = nil
        hasPendingShape = false
        refreshCanContinue()
        onDiscardShape?(shape.id)
    }

    /// Tira a forma das alças sem avisar a sessão e devolve o traço dela. É o desfazer da entrada "Desenhar" que a usa: ele já
    /// roda dentro da operação de desfazer, onde nada pode registrar outra entrada.
    func takePendingShape(_ id: UUID) -> InkStroke? {
        guard let shape = pendingShape, shape.id == id else { return nil }
        pendingShape = nil
        hasPendingShape = false
        refreshCanContinue()
        return shape.stroke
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
        case .pen: String(localized: "Lápis", comment: "Ferramenta de desenho")
        case .marker: String(localized: "Marcador", comment: "Ferramenta de desenho")
        case .highlighter: String(localized: "Marca-texto", comment: "Ferramenta de desenho")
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
        case .line: String(localized: "Linha", comment: "Forma que a tinta desenha")
        case .arrow: String(localized: "Seta", comment: "Forma que a tinta desenha")
        case .rectangle: String(localized: "Retângulo", comment: "Forma que a tinta desenha")
        case .ellipse: String(localized: "Elipse", comment: "Forma que a tinta desenha")
        case .curve: String(localized: "Curva", comment: "Forma que a tinta desenha")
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
        case .line, .arrow:
            String(
                localized: "Arraste de uma ponta à outra; com Shift, em ângulos de 45°", comment: "Dica de como desenhar uma linha ou seta")
        case .rectangle:
            String(localized: "Arraste de um canto ao oposto; com Shift, quadrado", comment: "Dica de como desenhar um retângulo")
        case .ellipse:
            String(localized: "Arraste de um canto ao oposto; com Shift, círculo", comment: "Dica de como desenhar uma elipse")
        case .curve:
            String(
                localized: "Arraste do começo ao fim e puxe as alças para curvar; com Shift, em ângulos de 45°",
                comment: "Dica de como desenhar uma curva")
        }
    }
}

/// Os textos do desenho que o menu Desenhar, o painel da barra lateral e o VoiceOver compartilham.
enum InkWording {
    static let eraser = String(localized: "Apagador", comment: "Ferramenta de desenho que apaga traços")
    static let noTool = String(localized: "Nenhuma Ferramenta", comment: "Item do menu Desenhar que desliga a ferramenta de desenho")
    /// O nome da mesma escolha no painel da barra lateral, onde o ícone é o ponteiro.
    static let cursor = String(localized: "Cursor", comment: "Painel Desenhar: nenhuma ferramenta ligada, o ponteiro comum")
    static let customColor = String(localized: "Cor personalizada", comment: "Fala: uma cor da tinta escolhida pela pessoa, fora da paleta")
    /// A tecla do apagador, sem modificador, com o mural em foco (as das ferramentas ficam em `InkTool.shortcutKey`).
    static let eraserKey: Character = "e"
    /// Como a dica mostra a tecla que desliga a ferramenta.
    static let noToolKeyName = "Esc"
    /// A ferramenta que liga dois cartões com uma seta que acompanha os cartões; tecla C, sem modificador, como as formas.
    static let connect = String(localized: "Ligar Cartões", comment: "Ferramenta de desenho que liga dois cartões com uma seta")
    static let connectKey: Character = "c"
    static let connectSystemImage = "rectangle.connected.to.line.below"
    static let connectHint = String(localized: "Arraste de um cartão até outro", comment: "Dica da ferramenta Ligar Cartões")

    /// O que Ligar Cartões faz, em uma frase, para o painel.
    static let connectSummary = String(
        localized: "Liga dois cartões com uma seta.", comment: "Painel Desenhar: o que a ferramenta Ligar Cartões faz")
    /// O trecho do aviso no mural que ensina a manter a ferramenta.
    static let keepToolHint = String(
        localized: "desliga ao soltar · ⇧ mantém", comment: "Aviso sobre o mural com uma ferramenta de desenho ligada")

    /// O que fazer com a forma recém-desenhada, ainda nas alças: o aviso no mural acrescenta isto.
    static let pendingShapeHint = String(
        localized: "Arraste as alças · Return conclui · ⌫ apaga", comment: "Aviso sobre o mural com uma forma nas alças")
    /// O mesmo, em frases, para a instrução do painel.
    static let pendingShapeInstruction = String(
        localized: "Arraste as alças para ajustar a forma. Return conclui e ⌫ apaga.",
        comment: "Painel Desenhar: instrução com uma forma nas alças")
    /// O aviso falado quando a forma solta vai para as alças.
    static let pendingShapeAnnouncement = String(
        localized: "Ajuste as alças; Return conclui", comment: "Aviso falado: a forma foi para as alças")
    /// O aviso da curva nas alças: nela, Return continua a curva a partir da ponta, e quem conclui é o Esc.
    static let pendingCurveHint = String(
        localized: "Arraste as alças · Return continua · Esc conclui · ⌫ apaga", comment: "Aviso sobre o mural com uma curva nas alças")
    /// O mesmo, em frases, para a instrução do painel.
    static let pendingCurveInstruction = String(
        localized: "Arraste as alças para ajustar a curva. Return continua a curva a partir da ponta, Esc conclui e ⌫ apaga.",
        comment: "Painel Desenhar: instrução com uma curva nas alças")
    /// O aviso falado quando a curva solta vai para as alças.
    static let pendingCurveAnnouncement = String(
        localized: "Ajuste as alças; Return continua a curva, Esc conclui", comment: "Aviso falado: a curva foi para as alças")
    /// O aviso falado quando Return acrescenta o último trecho possível (no teto, Return conclui).
    static let curveLastPieceAnnouncement = String(
        localized: "Curva continuada: arraste a nova ponta; Return conclui",
        comment: "Aviso falado: a curva ganhou o último trecho possível")
    /// O aviso falado quando não há espaço à vista para um trecho novo: a curva é concluída.
    static let curveNoRoomAnnouncement = String(
        localized: "Sem espaço para continuar a curva; ela foi concluída",
        comment: "Aviso falado: não coube outro trecho e a curva terminou")
    /// O aviso falado quando Return acrescenta um trecho à curva: o trecho novo aparece sem nada falar dele.
    static let curveContinuedAnnouncement = String(
        localized: "Curva continuada: arraste a nova ponta; Esc conclui", comment: "Aviso falado: a curva ganhou um trecho novo")

    /// A instrução do painel Desenhar, que muda com a ferramenta. Clicar no botão da ferramenta não desenha nada: é preciso
    /// manter o botão pressionado e arrastar no mural, e foi isso que as pessoas não perceberam. Com uma forma nas alças
    /// (`pendingShape`), a instrução diz como ajustá-la e concluí-la.
    static func instruction(
        for mode: InkToolbox.Mode?, pendingShape: Bool = false, canContinueCurve: Bool = true, letterShortcutsEnabled: Bool = true
    ) -> String {
        if pendingShape, case .shape(let kind) = mode {
            return kind == .curve && canContinueCurve ? pendingCurveInstruction : pendingShapeInstruction
        }
        return switch mode {
        case nil:
            if letterShortcutsEnabled {
                String(
                    localized: "Escolha uma ferramenta abaixo ou tecle P, M, H ou E.", comment: "Painel Desenhar: nenhuma ferramenta ligada"
                )
            } else {
                String(localized: "Escolha uma ferramenta abaixo.", comment: "Painel Desenhar com atalhos de letras desligados")
            }
        case .draw:
            String(
                localized: """
                    Mantenha o botão pressionado e arraste no mural. Solte para terminar. \
                    Depois de cada gesto a ferramenta desliga; Shift ao soltar a mantém. Esc sai.
                    """, comment: "Painel Desenhar: instrução do lápis, marcador e marca-texto")
        case .erase:
            String(
                localized: """
                    Mantenha o botão pressionado e arraste sobre os traços para apagá-los. \
                    Depois de cada gesto a ferramenta desliga; Shift ao soltar a mantém. Esc sai.
                    """, comment: "Painel Desenhar: instrução do apagador")
        case .shape(let kind):
            String(
                localized: """
                    \(kind.hint). Forma solta com Shift mantém a ferramenta. \
                    Depois de cada gesto a ferramenta desliga; Shift ao soltar a mantém. Esc sai.
                    """, comment: "Painel Desenhar: instrução das formas. O valor é a dica de como desenhar a forma.")
        case .connect:
            String(
                localized: """
                    Arraste de um cartão até outro. \
                    Depois de cada gesto a ferramenta desliga; Shift ao soltar a mantém. Esc sai.
                    """, comment: "Painel Desenhar: instrução de Ligar Cartões")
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

    static let howToSuffix = String(
        localized: "mantenha pressionado e arraste", comment: "Aviso sobre o mural nas primeiras vezes que uma ferramenta liga")

    /// O aviso pequeno sobre o mural com uma ferramenta ligada: “Lápis · desliga ao soltar · ⇧ mantém”. Nas primeiras ativações lembra também de
    /// manter o botão pressionado. `pending` é o ponto de entrada para o texto de uma forma já começada (a frente das formas
    /// o preenche); vazio, nada é acrescentado.
    static func statusHint(for mode: InkToolbox.Mode, showsHowTo: Bool, pending: String? = nil) -> String {
        var parts = [toolName(for: mode)]
        let hasPending = pending.map { !$0.isEmpty } ?? false
        // Com uma curva nas alças o aviso é o da curva (Return continua, Esc conclui): o texto genérico não vale.
        if !(hasPending && mode == .shape(.curve)) { parts.append(keepToolHint) }
        if let pending, hasPending { parts.append(pending) }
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
        default: String(localized: "\(count) traços", comment: "Fala: quantos traços de tinta o mural tem; o valor é a contagem")
        }
    }

    /// O aviso falado ao ligar, trocar ou desligar a ferramenta: o ponteiro muda de papel sem nada na tela dizer isso.
    static func announcement(for mode: InkToolbox.Mode?) -> String {
        switch mode {
        case .draw(.pen): String(localized: "Lápis ligado", comment: "Aviso falado ao ligar a ferramenta de desenho")
        case .draw(.marker): String(localized: "Marcador ligado", comment: "Aviso falado ao ligar a ferramenta de desenho")
        case .draw(.highlighter): String(localized: "Marca-texto ligado", comment: "Aviso falado ao ligar a ferramenta de desenho")
        case .shape(.line): String(localized: "Linha ligada", comment: "Aviso falado ao ligar a ferramenta de forma")
        case .shape(.arrow): String(localized: "Seta ligada", comment: "Aviso falado ao ligar a ferramenta de forma")
        case .shape(.rectangle): String(localized: "Retângulo ligado", comment: "Aviso falado ao ligar a ferramenta de forma")
        case .shape(.ellipse): String(localized: "Elipse ligada", comment: "Aviso falado ao ligar a ferramenta de forma")
        case .shape(.curve): String(localized: "Curva ligada", comment: "Aviso falado ao ligar a ferramenta de forma")
        case .erase: String(localized: "Apagador ligado", comment: "Aviso falado ao ligar o apagador")
        case .connect: String(localized: "Ferramenta Ligar Cartões ligada", comment: "Aviso falado ao ligar a ferramenta Ligar Cartões")
        case nil: String(localized: "Ferramenta de desenho desligada", comment: "Aviso falado ao desligar a ferramenta de desenho")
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
