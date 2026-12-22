import AppKit
import MuralKit
import SwiftUI

/// Cores e medidas do mural, com variante clara e escura.
///
/// Os fundos e o papel vêm da paleta escolhida nos Ajustes (`ThemeStore`); como são lidos no `body` das views, a
/// Observação redesenha quem os leu quando a paleta muda. Por isso cartões, janela e galeria não leem a cor no próprio corpo:
/// quem a desenha é uma folha (`ThemeFill`). Post-its e medidas não variam com a paleta.
enum Theme {
    /// Paleta que vale só durante o desenho de uma capa (ver `withCoverPalette`); fora disso é `nil` e as cores seguem a
    /// paleta ativa do app. Uma capa mostra o mural no tema dele, que pode não ser o da janela da frente.
    @MainActor private static var coverPalette: ThemePalette?

    /// As cores em uso: as da capa em desenho ou, fora dela, as da paleta ativa (lidas do `ThemeStore`, que a
    /// Observação acompanha).
    @MainActor fileprivate static var colors: ThemePalette.Colors { coverPalette?.colors ?? ThemeStore.shared.colors }

    /// Executa `draw` com os cartões lendo `palette` em vez da paleta ativa. É síncrono de propósito: nenhuma outra view
    /// é avaliada enquanto a troca vale, então a janela do app não vê a paleta da capa.
    @MainActor static func withCoverPalette<Result>(_ palette: ThemePalette, _ draw: () -> Result) -> Result {
        let previous = coverPalette
        coverPalette = palette
        defer { coverPalette = previous }
        return draw()
    }

    /// Fundo do mural e das coleções.
    @MainActor static var canvas: Color { colors.canvas }
    /// Tom mais fundo do mural, para o gradiente do fundo.
    @MainActor static var canvasDeep: Color { colors.canvasDeep }
    /// Fundo das telas de detalhe.
    @MainActor static var page: Color { colors.page }
    /// Papel dos cartões de texto.
    @MainActor static var paper: Color { colors.paper }
    /// Folha de trás da pasta: um tom entre o papel e o mural, mas opaco, para a mídia
    /// guardada atrás dela não aparecer através da folha.
    @MainActor static var paperBack: Color { colors.paperBack }

    /// A cor do mural já resolvida para uma aparência: uma cor fixa, que o desenho usa como está. Serve onde a cor é
    /// desenhada muitas vezes por quadro (o filtro de esmaecer de cada cartão); a cor dinâmica de `canvas` seria resolvida
    /// de novo em cada uma.
    @MainActor static func canvas(for appearance: PaletteAppearance) -> Color {
        canvas(for: appearance, in: coverPalette ?? ThemeStore.shared.palette)
    }

    /// O mesmo, numa paleta dada em vez da ativa.
    static func canvas(for appearance: PaletteAppearance, in palette: ThemePalette) -> Color {
        palette.tones(appearance).canvas.color()
    }

    /// A sombra dos cartões, já resolvida para a aparência (ver `PaletteTones.shadow`).
    @MainActor static func cardShadow(for appearance: PaletteAppearance) -> Color {
        (coverPalette ?? ThemeStore.shared.palette).tones(appearance).shadow.color(opacity: PaletteTones.shadowOpacity)
    }

    // MARK: Cantos

    // Cada papel de forma tem um nome e um número só: nenhuma view de cartão escreve um raio. Toda forma arredondada do
    // cartão é `.continuous` (o canto de `.rect(cornerRadius:)`); misturar com o canto circular deixa o recorte, o fundo e o
    // anel do mesmo cartão com curvas diferentes.

    /// Cartão de papel: nota, lista, pasta, link, música, lembrete, contato e cartões de apps.
    static let cardCorner: CGFloat = 10
    /// Foto e vídeo soltos no mural: um pouco mais redondos que o papel.
    static let mediaCorner: CGFloat = 12
    /// Post-it: papel de verdade, quase reto.
    static let stickyCorner: CGFloat = 3
    /// O menor raio da legenda, que mora dentro do cartão. Perto de um canto ela acompanha o raio do cartão menos o recuo
    /// (`ConcentricRectangle` sob o `containerShape` do `CardButton`); quando o recuo come o raio, fica neste piso em vez de virar
    /// uma quina.
    static let insetCorner: CGFloat = 4
    /// A faixa do evento do Calendário: fica longe dos cantos do cartão, então o raio é fixo. Também não depende de
    /// `containerShape`, que a capa e a exportação não põem.
    static let eventBlockCorner: CGFloat = 5
    /// O ícone do site no cartão de link (10 pt): a proporção de um ícone de app.
    static let iconCorner: CGFloat = 2

    /// O canto de uma forma de dentro do cartão: concêntrico com o do cartão, nunca abaixo de `insetCorner`.
    static var insetCorners: Edge.Corner.Style { .concentric(minimum: .fixed(insetCorner)) }

    /// O raio do cartão de um tipo: post-it, foto e vídeo têm o próprio; os demais, o do papel. O PDF é papel.
    static func corner(for kind: ItemKind) -> CGFloat {
        switch kind {
        case .sticky: stickyCorner
        case .image, .video: mediaCorner
        default: cardCorner
        }
    }

    /// A forma do cartão de um tipo, para o recorte, o fundo e os anéis de seleção e de foco.
    static func shape(for kind: ItemKind) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: corner(for: kind), style: .continuous)
    }

    /// A forma do cartão de papel.
    static var cardShape: RoundedRectangle { shape(for: .text) }

    /// Quanto da cor da tag cobre o papel do cartão; o cartão continua opaco.
    static let tagWash: Double = 0.18
    /// Quanto da cor da tag cobre a folha de trás da pasta, que é mais clara que a da frente.
    static let tagWashBack: Double = 0.26

    /// Post-its mantêm o tom pastel nos dois modos, como papel de verdade.
    static func sticky(_ color: StickyColor?) -> Color {
        switch color ?? .yellow {
        case .yellow: Color(red: 1.00, green: 0.93, blue: 0.62)
        case .pink: Color(red: 0.99, green: 0.84, blue: 0.88)
        case .orange: Color(red: 0.98, green: 0.45, blue: 0.33)
        case .blue: Color(red: 0.82, green: 0.90, blue: 0.99)
        case .green: Color(red: 0.83, green: 0.94, blue: 0.80)
        }
    }

    /// Texto escuro sobre post-it, legível em qualquer modo.
    static let stickyInk = Color.black.opacity(0.9)
    /// Nos papéis tingidos, a cor secundária do sistema perde contraste.
    static let cardMetadata = Color.primary.opacity(0.85)
}

/// Fundo de cada nível: o mural deixa passar um pouco do material da janela (`MuralApp`), e as
/// páginas de pasta e de item ficam foscas sobre o mural, que aparece só como um borrão de cor.
/// Com Reduzir Transparência, os três ficam sólidos, nas cores de `Theme.canvas` e `Theme.page`.
/// Cartões, post-its e mídia continuam sempre opacos: são conteúdo, não fundo.
enum Surface {
    /// O mural, logo acima do material da janela.
    case board
    /// A página de uma pasta aberta, por cima do mural.
    case collectionPage
    /// A página de um item aberto, por cima do mural ou da pasta.
    case itemPage
}

/// O fundo de um nível (`Surface`), já respeitando Reduzir Transparência.
struct SurfaceFill: View {
    let surface: Surface
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Quanto da cor da página cobre o material sobre o mural: o mural vira só um tom por trás.
    private static let pageTint = 0.82

    init(_ surface: Surface) {
        self.surface = surface
    }

    var body: some View {
        if reduceTransparency {
            solid
        } else {
            switch surface {
            case .board:
                // Um gradiente leve, de cima para baixo, dá profundidade ao mural; a cobertura do material
                // (`boardTint`) é pouca, para o mural parecer vidro e se distinguir da barra lateral (mais encorpada);
                // os cartões, opacos e com sombra, continuam se destacando. Nas paletas geradas, quanto mais coloridas, mais
                // cedo o tom fundo chega ao pé do mural, e o gradiente aparece um pouco mais; as quatro desenhadas à
                // mão ficam na parada de sempre (1), que já foi afinada para elas.
                let palette = ThemeStore.shared.palette
                LinearGradient(
                    stops: [
                        .init(color: Theme.canvas, location: 0),
                        .init(color: Theme.canvasDeep, location: palette.gradientDeepStop),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .opacity(palette.boardTint)
            case .collectionPage:
                Rectangle().fill(.regularMaterial).overlay(Theme.canvas.opacity(Self.pageTint))
            case .itemPage:
                Rectangle().fill(.regularMaterial).overlay(Theme.page.opacity(Self.pageTint))
            }
        }
    }

    private var solid: Color {
        surface == .itemPage ? Theme.page : Theme.canvas
    }
}

/// Uma cor do tema desenhada por uma view-folha. Quem a usa (um cartão, a raiz da janela, a galeria) não lê a cor no próprio
/// corpo: quando o tema muda, a Observação refaz só esta folha. Lida no corpo do cartão, a cor refazia o cartão inteiro a cada
/// passo da roda de cor do tema próprio (a nota mede o texto de novo); lida na raiz da janela, a janela inteira.
struct ThemeFill<S: Shape>: View {
    private let tone: KeyPath<ThemePalette.Colors, Color>
    private let shape: S

    init(_ tone: KeyPath<ThemePalette.Colors, Color>, in shape: S) {
        self.tone = tone
        self.shape = shape
    }

    var body: some View {
        #if DEBUG
        let _ = Theme.noteEvaluation(\.fills)
        #endif
        shape.fill(Theme.colors[keyPath: tone])
    }
}

extension View {
    /// Sombra suave dos cartões sobre o mural, no matiz da paleta.
    func cardShadow() -> some View {
        modifier(CardShadow())
    }

    /// Folha de papel dos cartões de nota, lista e pasta. Com `tint`, a cor da tag cobre o papel
    /// em `Theme.tagWash`; o fundo continua opaco.
    func paperSheet(tint: Color? = nil) -> some View {
        #if DEBUG
        Theme.noteEvaluation(\.cards)
        #endif
        return padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ThemeFill(\.paper, in: Theme.cardShape)
                    .overlay {
                        if let tint {
                            Theme.cardShape.fill(tint.opacity(Theme.tagWash))
                        }
                    }
            }
            .cardShadow()
    }
}

/// A sombra dos cartões. Lê a aparência do ambiente e usa a cor já resolvida: há uma sombra por cartão, e uma cor
/// dinâmica seria resolvida de novo em cada uma a cada quadro de animação (o preto fixo de antes não tinha esse custo).
/// Ler a paleta no `body` faz a sombra mudar junto com o tema; o corpo é o do modificador, não o do cartão, que não é refeito.
private struct CardShadow: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.shadow(
            color: Theme.cardShadow(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast)), radius: 6, y: 3)
    }
}

extension PaletteColor {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

#if DEBUG
/// Os testes provam com estas contagens que mudar o tema reavalia as folhas de cor, e não os corpos dos cartões.
extension Theme {
    struct Evaluations: Equatable {
        /// Corpos de cartão que pedem a folha de papel (`paperSheet` é chamado dentro do corpo do cartão).
        var cards = 0
        /// Folhas de cor.
        var fills = 0
        /// Leituras da cor do mural pelo esmaecer dos cartões.
        var emphasis = 0
    }

    @MainActor private(set) static var evaluations = Evaluations()

    @MainActor static func noteEvaluation(_ counter: WritableKeyPath<Evaluations, Int>) {
        evaluations[keyPath: counter] += 1
    }
}
#endif

/// Escala a 100% de zoom. A nota tem um título próprio e o post-it adapta o corpo ao papel.
enum CardType {
    /// Título do cartão (semibold).
    static let titleSize: CGFloat = 14
    /// Corpo do texto.
    static let bodySize: CGFloat = 13
    /// Legenda e metadado, em cor secundária.
    static let captionSize: CGFloat = 11
    /// O menor tamanho de letra permitido numa face de cartão.
    static let floor: CGFloat = 10

    static let noteTitleSize: CGFloat = 17
    static var noteTitle: Font { .system(size: noteTitleSize, weight: .bold, design: .serif) }
    static var title: Font { .system(size: titleSize, weight: .semibold) }
    static var body: Font { .system(size: bodySize) }
    static var caption: Font { .system(size: captionSize) }
}

extension Font {
    /// Texto corrido das notas e legendas.
    static let reading = Font.system(.body, design: .serif)
    /// Título de página (lembrete, nota, lista, contato, música): o título grande do sistema, que acompanha o texto.
    static let pageTitle = Font.largeTitle.weight(.bold)
}
