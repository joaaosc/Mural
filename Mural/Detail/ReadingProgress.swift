import Foundation
import Observation

/// O quanto da página aberta já foi lido, no texto que a pílula de zoom mostra.
enum ReadingProgressValue: Equatable, Sendable {
    /// PDF: a página de agora e o total (a partir de 1).
    case page(Int, pages: Int)
    /// Nota: a posição da rolagem, de 0 a 100.
    case percent(Int)
    /// Livro: capítulo e página dentro dele (a partir de 1), como o leitor calcula.
    case book(chapter: Int, chapters: Int, page: Int, pages: Int)

    /// O que aparece na pílula.
    var text: String {
        switch self {
        case .page(let current, let pages):
            String(localized: "página \(current) de \(pages)", comment: "Progresso na pílula de zoom: página atual e total")
        case .percent(let percent): Self.percentText(percent)
        case .book(let chapter, let chapters, let page, let pages):
            String(
                localized: "Cap. \(chapter) de \(chapters) · pág. \(page) de \(pages)",
                comment: "Progresso do livro na pílula de zoom. Os valores são capítulo, total de capítulos, página e total de páginas.")
        }
    }

    /// O rótulo de acessibilidade: o texto por extenso (o do livro é o mesmo que o rodapé do leitor tinha).
    var spokenLabel: String {
        switch self {
        case .page(let current, let pages):
            String(localized: "Página \(current) de \(pages)", comment: "Fala do progresso no PDF: página atual e total")
        case .percent(let percent):
            String(localized: "\(percent) por cento lido", comment: "Fala do progresso na nota; o valor é de 0 a 100")
        case .book(let chapter, let chapters, let page, let pages):
            String(
                localized: "Capítulo \(chapter) de \(chapters) · página \(page) de \(pages)",
                comment: "Fala do progresso do livro. Os valores são capítulo, total de capítulos, página e total de páginas.")
        }
    }

    /// O texto mais largo que este valor pode ter (a posição no fim): a pílula reserva essa largura e não pula a cada dígito.
    var sizingText: String {
        switch self {
        case .page(_, let pages): Self.page(pages, pages: pages).text
        case .percent: Self.percentText(100)
        case .book(_, let chapters, _, let pages): Self.book(chapter: chapters, chapters: chapters, page: pages, pages: pages).text
        }
    }

    /// Fonte e entrelinha valem para a nota e para o livro; o PDF não tem texto corrido que o app possa refazer.
    var showsComfortMenu: Bool {
        if case .page = self { return false }
        return true
    }

    /// O papel só vale para o livro (ver `ReadingPaper`).
    var appliesPaper: Bool {
        if case .book = self { return true }
        return false
    }

    /// O livro mantém o id que o indicador do rodapé tinha.
    var accessibilityID: String {
        if case .book = self { return "book-page-indicator" }
        return "detail-reading-progress"
    }

    private static func percentText(_ percent: Int) -> String {
        (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// Posição da rolagem de uma página de texto, de 0 a 100, com a mesma conta que restaura a posição de leitura
    /// (`ReadingPosition.itemTargetY`): o alto é `-recuo de cima` e o fim, a altura do conteúdo menos a da área útil mais o
    /// recuo de baixo. `nil` antes da primeira medida (conteúdo ou área ainda sem tamanho). Texto que cabe inteiro vale 100.
    static func scrollPercent(
        offset: Double, contentHeight: Double, viewportHeight: Double, insetTop: Double = 0, insetBottom: Double = 0
    ) -> Int? {
        let values = [offset, contentHeight, viewportHeight, insetTop, insetBottom]
        guard values.allSatisfy(\.isFinite), contentHeight > 0, viewportHeight > 0 else { return nil }
        let minimum = -insetTop
        let maximum = contentHeight - viewportHeight + insetBottom
        guard maximum > minimum else { return 100 }
        let fraction = (offset - minimum) / (maximum - minimum)
        return Int((min(max(fraction, 0), 1) * 100).rounded())
    }
}

/// O progresso da página aberta, lido só pela pílula de zoom. Mora no `DetailZoomController` (uma instância por janela).
///
/// A página (PDF, nota, livro) publica o valor; cada publicação diz de quem é (`owner`, o id do cartão), e só o dono retira o
/// que publicou: a página que sai depois de a nova ter publicado não apaga o valor da nova.
@MainActor
@Observable
final class ReadingProgress {
    private(set) var value: ReadingProgressValue?

    @ObservationIgnored private var owner: UUID?

    /// Grava só quando muda: a rolagem manda a mesma porcentagem várias vezes, e a pílula não redesenha à toa.
    func publish(_ value: ReadingProgressValue, owner: UUID) {
        if self.owner != owner { self.owner = owner }
        if self.value != value { self.value = value }
    }

    func withdraw(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        if value != nil { value = nil }
    }
}
