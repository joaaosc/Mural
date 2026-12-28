import CoreGraphics

/// Medidas da página do cartão a partir da área que a janela oferece: quanto a coluna de leitura de cada tipo pode ocupar.
///
/// Os valores de antes (nota 600, lista 560, post-it 420, PDF 900…) são os mínimos: numa janela pequena a página fica como
/// sempre foi e, numa tela grande, a coluna cresce até um teto que ainda é confortável de ler. Tudo aqui é conta pura, sem
/// SwiftUI, para os limites poderem ser testados.
public struct ReadingLayout: Equatable, Sendable {
    /// Margem lateral das páginas (o `padding(.horizontal, 40)` de cada tela de detalhe).
    public static let sideMargin: CGFloat = 40
    /// Coluna de metadados ao lado da foto.
    public static let metadataWidth: CGFloat = 220
    /// Coluna da paleta, à esquerda da foto.
    public static let paletteWidth: CGFloat = 30
    /// Espaço entre a paleta, a foto e os metadados.
    public static let imageColumnSpacing: CGFloat = 22
    /// Margem de cima da página da foto e espaço reservado embaixo para a pílula de ações.
    public static let imageVerticalChrome: CGFloat = 80 + 110

    /// Largura e altura máxima da coluna de um tipo. `width` nil: a página usa a largura toda (link, vídeo).
    public struct Column: Equatable, Sendable {
        public var width: CGFloat?
        public var maxHeight: CGFloat?

        public init(width: CGFloat?, maxHeight: CGFloat? = nil) {
            self.width = width
            self.maxHeight = maxHeight
        }
    }

    /// Área da página já sem as margens laterais. Zero enquanto a página não foi medida: aí valem os mínimos.
    public let available: CGSize

    public init(available: CGSize) {
        self.available = CGSize(width: Self.sanitized(available.width), height: Self.sanitized(available.height))
    }

    /// A partir do tamanho inteiro da página, como a janela a mede.
    public init(pageSize: CGSize) {
        self.init(available: CGSize(width: pageSize.width - 2 * Self.sideMargin, height: pageSize.height))
    }

    /// Passo, em pontos, com que a medida da página é arredondada (`steppedPageSize`).
    public static let measureStep: CGFloat = 8

    /// Arredonda a largura e a altura da página para baixo, em degraus de 8 pt. Ao arrastar a borda da janela chega uma
    /// medida por quadro; com o degrau, as colunas (e o refluxo do texto) só mudam a cada 8 pt. Valores inválidos ou
    /// zerados passam intactos: o `init` os trata.
    public static func steppedPageSize(_ size: CGSize) -> CGSize {
        func stepped(_ value: CGFloat) -> CGFloat {
            value.isFinite && value > 0 ? (value / measureStep).rounded(.down) * measureStep : value
        }
        return CGSize(width: stepped(size.width), height: stepped(size.height))
    }

    // MARK: Colunas

    /// Nota em leitura na escala 1: 62 % da largura, entre 600 e 1.100 pt.
    public var noteWidth: CGFloat { noteWidth(scale: 1) }

    /// Nota em leitura com o zoom do texto: a largura de `noteWidth` vezes a escala, até a largura útil da página. Fonte e
    /// coluna crescem juntas, então o número de letras por linha não muda; só a escala 1 reproduz a coluna de antes.
    public func noteWidth(scale: CGFloat) -> CGFloat {
        scaled(Self.clamp(0.62 * available.width, 600, 1100), by: scale)
    }

    /// Nota em edição: a coluna de leitura mais 80 pt (eram 680 para 600), para o Markdown cru caber na mesma linha.
    public var noteEditorWidth: CGFloat { noteWidth + 80 }

    /// Lista, lembrete e contato na escala 1: 55 % da largura, entre 560 e 900 pt.
    public var formWidth: CGFloat { formWidth(scale: 1) }

    /// Lista, lembrete e contato com o zoom do texto (mesma regra de `noteWidth(scale:)`).
    public func formWidth(scale: CGFloat) -> CGFloat {
        scaled(Self.clamp(0.55 * available.width, 560, 900), by: scale)
    }

    /// Escala do texto em que a coluna do tipo ocupa exatamente a largura útil da página; `nil` nos tipos cuja página de
    /// texto não tem coluna medida. Abaixo de 1 a coluna já passa da largura (janela estreita); sem medida vale 1.
    public func fitTextScale(for kind: ItemKind) -> CGFloat? {
        let base: CGFloat
        switch kind {
        case .text: base = noteWidth
        case .checklist, .reminder, .contact: base = formWidth
        default: return nil
        }
        return available.width > 0 ? available.width / base : 1
    }

    /// PDF: a largura toda menos 64 pt de cada lado, entre os 900 de antes e 1.400.
    public var pdfWidth: CGFloat { Self.clamp(available.width - 2 * 64, 900, 1400) }

    /// PDF em duas páginas lado a lado: a mesma conta de `pdfWidth`, com o teto em 2.400 pt (as duas páginas pedem o dobro).
    public var pdfTwoPagesWidth: CGFloat { Self.clamp(available.width - 2 * 64, 900, 2400) }

    /// Livro: duas páginas lado a lado a partir de 1.000 pt de largura útil (cada uma com pelo menos 500); abaixo, uma.
    public static let bookTwoPagesMinWidth: CGFloat = 1000

    public var bookShowsTwoPages: Bool { available.width >= Self.bookTwoPagesMinWidth }

    /// Largura da área do livro: uma página até 680 pt ou duas até 1.360, nunca mais que a largura útil. Sem medida, uma página
    /// de 680.
    public var bookWidth: CGFloat {
        let ceiling: CGFloat = bookShowsTwoPages ? 1360 : 680
        return available.width > 0 ? min(available.width, ceiling) : ceiling
    }

    /// PDF com zoom manual: a largura útil toda (nunca menos que `pdfWidth`), para o documento ampliado não ficar numa janela
    /// estreita com rolagem lateral. Ajustado à página, vale `pdfWidth` (`pdfTwoPagesWidth` em duas páginas).
    public func pdfWidth(isFitted: Bool, twoPages: Bool = false) -> CGFloat {
        let fitted = twoPages ? pdfTwoPagesWidth : pdfWidth
        return isFitted ? fitted : max(fitted, available.width)
    }

    /// Post-it ampliado: 60 % do lado menor da página, entre 420 e 720 pt.
    public var stickySide: CGFloat { Self.clamp(0.6 * min(available.width, available.height), 420, 720) }

    /// Faixas do álbum ou playlist: 60 % da largura, entre 640 e 800 pt.
    public var musicTracksWidth: CGFloat { Self.clamp(0.6 * available.width, 640, 800) }

    /// Capa do álbum: 240 pt em janelas comuns, até 320 em telas largas (22 % da largura).
    public var musicArtworkSide: CGFloat { Self.clamp(0.22 * available.width, 240, 320) }

    /// Maior altura da foto: 85 % do espaço entre a margem de cima e a pílula de ações, nunca menos que os 62 % da altura
    /// da página de antes.
    public var imageMaxHeight: CGFloat {
        max(0.62 * available.height, 0.85 * max(0, available.height - Self.imageVerticalChrome))
    }

    /// Menor largura da foto: abaixo disso a página é estreita demais e a coluna de metadados sai de cena.
    public static let minImageWidth: CGFloat = 120

    /// Largura que sobra à foto com a coluna de metadados ao lado (pode ser pequena ou negativa em página estreita).
    private var imageWidthBesideMetadata: CGFloat {
        available.width - Self.metadataWidth - Self.paletteWidth - 2 * Self.imageColumnSpacing
    }

    /// A coluna de metadados só aparece quando a foto ainda fica com pelo menos 120 pt ao lado dela. Sem medida (zero), aparece:
    /// a página ainda não foi desenhada.
    public var showsMetadataColumn: Bool {
        available.width <= 0 || imageWidthBesideMetadata >= Self.minImageWidth
    }

    /// Maior largura da foto: o que sobra ao lado da paleta e dos metadados (ou, em página estreita, só da paleta), nunca
    /// menos que 120 pt. Zero enquanto a página não foi medida.
    public var imageMaxWidth: CGFloat {
        guard available.width > 0 else { return 0 }
        if showsMetadataColumn { return imageWidthBesideMetadata }
        return max(Self.minImageWidth, available.width - Self.paletteWidth - Self.imageColumnSpacing)
    }

    /// Tamanho da foto ajustada à página, mantendo a proporção (largura ÷ altura). Pode ampliar uma foto pequena, como antes.
    public func imageSize(aspectRatio: CGFloat) -> CGSize {
        let ratio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1
        let maxHeight = imageMaxHeight
        let maxWidth = imageMaxWidth
        guard maxHeight > 0, maxWidth > 0 else { return .zero }
        let width = min(maxWidth, maxHeight * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    /// Margem lateral das páginas centradas (áudio, vídeo, arquivo, cartão de app): os 110 pt de antes numa página de 700 pt ou
    /// mais e, abaixo disso, menos, até `sideMargin`: numa janela estreita o conteúdo cabe em vez de ser cortado. Sem medida,
    /// os 110 de antes.
    public var centeredPageMargin: CGFloat {
        guard available.width > 0 else { return Self.centeredPageMaxMargin }
        let page = available.width + 2 * Self.sideMargin
        return Self.clamp((page - 480) / 2, Self.sideMargin, Self.centeredPageMaxMargin)
    }

    public static let centeredPageMaxMargin: CGFloat = 110

    /// A coluna de cada tipo de cartão, num lugar só.
    public func column(for kind: ItemKind) -> Column {
        switch kind {
        case .text: Column(width: noteWidth)
        case .sticky: Column(width: stickySide, maxHeight: stickySide)
        case .checklist, .reminder, .contact, .fileReference, .appLink: Column(width: formWidth)
        case .pdf, .book, .table, .plot: Column(width: pdfWidth)
        case .image: Column(width: imageMaxWidth, maxHeight: imageMaxHeight)
        case .music: Column(width: musicTracksWidth)
        case .link, .video, .audio, .folder: Column(width: nil)
        }
    }

    // MARK: Contas

    /// A largura base vezes a escala, até a largura útil. Nunca abaixo da base nem com escala menor que 1 (a faixa do zoom
    /// começa em 1): numa janela estreita a coluna é a de sempre.
    private func scaled(_ base: CGFloat, by scale: CGFloat) -> CGFloat {
        let scale = scale.isFinite ? max(1, scale) : 1
        return min(base * scale, max(base, available.width))
    }

    private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    /// Medida inválida (negativa, infinita ou NaN) vira zero: a página fica com os mínimos em vez de quebrar o layout.
    private static func sanitized(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(0, value) : 0
    }
}
