import AppKit

extension BoardLayout {
    /// Letra única do texto livre, em pontos do mural. Um pouco acima do corpo dos cartões (13 a 14): é texto solto, sem papel por trás.
    public static let freeTextFontSize = 15.0
    /// Distância entre o texto livre e as bordas da caixa.
    public static let freeTextInset = 8.0

    /// Altura que o texto pede numa caixa desta largura, com as margens, arredondada para cima em passos de 4 pontos (a folga
    /// cobre a diferença entre esta medida e o desenho do SwiftUI).
    public static func fittedFreeTextHeight(of text: String, width: Double) -> Double {
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: max(1, width - 2 * freeTextInset), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: freeTextFontSize)])
        return ((bounds.height + 2 * freeTextInset + 2) / 4).rounded(.up) * 4
    }

    /// Tamanho em que um texto livre aparece: num mural antigo em que um texto longo foi gravado com altura menor do que ele pede, a caixa
    /// cresce para baixo até o teto. Vale para o mural, a capa, a imagem exportada e o Finder; o que está gravado não muda.
    public static func displayedFreeTextSize(of text: String, in base: BoardSize) -> BoardSize {
        // 8.000 letras já passam do teto na caixa mais larga: medir um texto de megabytes seguraria o desenho.
        let needed = min(fittedFreeTextHeight(of: String(text.prefix(8_000)), width: base.width), maximumFreeTextSize.height)
        return needed > base.height ? BoardSize(width: base.width, height: needed) : base
    }
}
