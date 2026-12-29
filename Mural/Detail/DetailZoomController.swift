import Foundation
import MuralKit
import Observation

/// O que a página aberta deixa ampliar: o texto (nota, lista, lembrete, contato e livro), a foto ou o PDF.
enum DetailZoomTarget: Equatable {
    case none
    case text
    case image
    case pdf

    /// Em edição, a nota e o post-it também aceitam o zoom da letra (a mesma escala da leitura); o post-it parado não.
    init(kind: ItemKind, isEditing: Bool) {
        switch kind {
        case .sticky: self = isEditing ? .text : .none
        case .text: self = .text
        // O livro usa a escala do texto da página: o capítulo reflui nas colunas com a letra maior.
        case .checklist, .reminder, .contact, .fileReference, .book: self = .text
        case .image: self = .image
        case .pdf: self = .pdf
        case .link, .video, .audio, .music, .folder, .appLink, .table, .plot: self = .none
        }
    }
}

/// Comandos de zoom do PDF aberto. O `PDFView` é do AppKit e fica com o `PDFKitView`, que entrega estes comandos.
struct PDFZoomCommands {
    var zoomIn: () -> Void
    var zoomOut: () -> Void
    var fit: () -> Void
    var actualSize: () -> Void
    /// Limites do próprio `PDFView` (`canZoomIn` e `canZoomOut`).
    var canZoomIn: () -> Bool = { true }
    var canZoomOut: () -> Bool = { true }
    /// `PDFView.autoScales`: o PDF está no ajuste (quadro de antes) ou com zoom manual (quadro na largura útil toda).
    var isFitted: () -> Bool = { true }
}

/// Zoom da página do cartão: ⌘= ⌘− ⌘0 e a pílula do alto da página agem aqui enquanto uma página está aberta.
///
/// Uma instância por aba selecionada: só a aba aberta fica montada (com `.id(tab.id)`), então o controlador é recriado a cada
/// troca de aba. A escala do texto vale para todas as páginas e fica gravada (`detailTextScale`); o zoom da foto é
/// da página aberta e volta a "ajustar" ao trocar de página; o do PDF é do próprio `PDFView`, que já grava a escala na posição
/// de leitura.
@MainActor
@Observable
final class DetailZoomController {
    static let textScaleKey = "detailTextScale"
    static let textScaleRange: ClosedRange<Double> = 1.0...2.4
    static let textScaleStep = 0.1
    /// Cada ⌘= ou ⌘− na foto multiplica ou divide a escala por este fator.
    static let imageStep: CGFloat = 1.25
    /// Teto da foto: 800 % do tamanho real, ou quatro vezes o ajuste numa foto pequena ampliada.
    static let imageMaxScale: CGFloat = 8
    /// Teto da foto em pontos: o lado da foto ampliada não passa de 20 vezes o do quadro (a área visível). Sem isso, uma
    /// foto enorme ajustada a 15 % chegaria a 800 % e pediria um quadro de dezenas de milhares de pontos.
    static let imageMaxFrameFactor: CGFloat = 20

    /// Muda com a página aberta (`RootView`).
    var target: DetailZoomTarget = .none
    weak var imageAnalysis: ImageDetailAnalysis?

    /// Multiplicador das fontes da página (1,0 a 2,4); a coluna de leitura cresce junto (`ReadingLayout.noteWidth(scale:)`).
    private(set) var textScale: Double

    /// Escala em que a coluna da página aberta ocupa a largura útil, já no passo de 0,1 e dentro da faixa, informada pela
    /// própria página a cada mudança de largura (`updateTextFitScale`). `nil`: a página não tem coluna de texto medida.
    private(set) var fitWidthTextScale: Double?

    /// Escala da foto em relação ao tamanho real (1 = um pixel por ponto). `nil`: ajustada à página.
    private(set) var imageScale: CGFloat?

    /// Escala da foto ajustada à página, informada pela própria foto a cada mudança de tamanho (`updateImageFitScale`).
    private(set) var imageFitScale: CGFloat = 1

    /// Sobe a cada mudança de escala do PDF, só para a pílula e o menu reavaliarem `canZoomIn` e `canZoomOut`.
    private(set) var pdfRevision = 0

    /// Quanto da página aberta já foi lido (PDF, nota, livro): as páginas publicam, só a pílula lê.
    let progress = ReadingProgress()

    /// Largura da pílula de zoom em pontos, medida pela própria pílula (0 sem pílula). A pílula varia (PDF e livro têm botões e o
    /// menu "Aa" a mais), então a fileira de etiquetas da página reserva o espaço por esta medida e não por um número fixo.
    /// Só muda quando a pílula troca de conteúdo, nunca a cada quadro.
    private(set) var pillWidth: CGFloat = 0

    /// Largura do botão Voltar em pontos dentro de uma página (0 fora de página), medida pela própria barra flutuante: o rótulo
    /// varia por idioma ("Voltar", "Back", "Zurück", "Retour", "Volver") e a fileira de etiquetas acompanha sem encostar nele.
    private(set) var backButtonWidth: CGFloat = 0

    /// Espaço mínimo que a fileira de etiquetas deixava à direita antes de a reserva seguir a pílula (páginas sem pílula).
    static let tagsMinimumReserve: CGFloat = 190
    /// Espaço mínimo à esquerda para a fileira de etiquetas antes de a medida do botão Voltar chegar.
    static let tagsMinimumLeadingReserve: CGFloat = 100
    /// Entre a borda da janela e a pílula (12 pt de margem) mais 12 pt de respiro até a primeira etiqueta.
    static let tagsPillGap: CGFloat = 24

    /// O quanto a fileira de etiquetas deixa livre à direita para não passar por baixo da pílula de largura `pillWidth`.
    static func tagsTrailingReserve(pillWidth: CGFloat) -> CGFloat {
        max(tagsMinimumReserve, pillWidth + tagsPillGap)
    }

    /// O quanto a fileira de etiquetas deixa livre à esquerda para não encostar no botão Voltar de largura `backButtonWidth`.
    static func tagsLeadingReserve(backButtonWidth: CGFloat) -> CGFloat {
        max(tagsMinimumLeadingReserve, backButtonWidth + tagsPillGap)
    }

    /// Quem mediu a largura atual: a pílula que saiu de cena só zera a medida se ela ainda for a dona (ver `clearPillWidth`).
    @ObservationIgnored private var pillOwner: UUID?

    func updatePillWidth(_ width: CGFloat, owner: UUID? = nil) {
        pillOwner = owner
        let rounded = width.isFinite ? max(0, width.rounded()) : 0
        if rounded != pillWidth { pillWidth = rounded }
    }

    func updateBackButtonWidth(_ width: CGFloat) {
        let rounded = width.isFinite ? max(0, width.rounded()) : 0
        if rounded != backButtonWidth { backButtonWidth = rounded }
    }

    /// A pílula saiu da tela. Ao trocar de página, a pílula nova pode medir a MESMA largura antes de a antiga sair: o zero da antiga
    /// apagaria a medida da nova (que não mede de novo, o tamanho não mudou). Só zera quem ainda é o dono da medida.
    func clearPillWidth(owner: UUID) {
        guard pillOwner == owner else { return }
        updatePillWidth(0)
    }

    @ObservationIgnored private var pdf: PDFZoomCommands?
    @ObservationIgnored private var pdfOwner: ObjectIdentifier?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        textScale = Self.normalizedTextScale(defaults.object(forKey: Self.textScaleKey) as? Double ?? 1)
    }

    // MARK: Estado

    /// Escala em uso na foto: a escolhida ou a do ajuste.
    var effectiveImageScale: CGFloat { imageScale ?? imageFitScale }

    /// O menor entre o teto da escala (800 % ou 4 × o ajuste) e o teto em pontos (20 × o ajuste), nunca abaixo do tamanho real.
    var maxImageScale: CGFloat {
        max(1, min(max(Self.imageMaxScale, imageFitScale * 4), imageFitScale * Self.imageMaxFrameFactor))
    }

    /// "Ajustar à largura" está ao alcance: página de texto com coluna medida e escala ainda diferente da do ajuste (no teto,
    /// um ajuste que passa de 2,4 vale 2,4 e o botão se apaga ali).
    var canFitTextWidth: Bool {
        target == .text && fitWidthTextScale.map { $0 != textScale } == true
    }

    /// O `PDFView` está no ajuste automático (acompanha a janela). Sem PDF montado vale ajustado: o quadro começa como sempre foi.
    var pdfIsFitted: Bool {
        _ = pdfRevision
        return pdf?.isFitted() ?? true
    }

    var canZoomIn: Bool {
        switch target {
        case .none: false
        case .text: textScale < Self.textScaleRange.upperBound - 0.001
        case .image: effectiveImageScale < maxImageScale - 0.001
        // O `PDFView` decide os próprios limites (`min/maxScaleFactor`); `pdfRevision` refaz a conta a cada mudança de escala.
        case .pdf: pdfCanZoomIn
        }
    }

    var canZoomOut: Bool {
        switch target {
        case .none: false
        case .text: textScale > Self.textScaleRange.lowerBound + 0.001
        // Só afasta quem está acima do ajuste: abaixo dele (100 % de uma foto pequena) afastar ampliaria a foto.
        case .image: effectiveImageScale > imageFitScale * 1.001
        case .pdf: pdfCanZoomOut
        }
    }

    private var pdfCanZoomIn: Bool {
        _ = pdfRevision
        return pdf?.canZoomIn() ?? false
    }

    private var pdfCanZoomOut: Bool {
        _ = pdfRevision
        return pdf?.canZoomOut() ?? false
    }

    // MARK: Comandos (menu Visualizar e pílula)

    func zoomIn() {
        switch target {
        case .none: break
        case .text: setTextScale(textScale + Self.textScaleStep)
        case .image: imageScale = Self.normalized(nextImageScale(up: true), fit: imageFitScale)
        case .pdf:
            pdf?.zoomIn()
            pdfScaleDidChange()
        }
    }

    func zoomOut() {
        switch target {
        case .none: break
        case .text: setTextScale(textScale - Self.textScaleStep)
        case .image:
            guard canZoomOut else { break }
            imageScale = Self.normalized(max(nextImageScale(up: false), imageFitScale), fit: imageFitScale)
        case .pdf:
            pdf?.zoomOut()
            pdfScaleDidChange()
        }
    }

    /// ⌘0, Tamanho Real: texto em 100 %, foto com um pixel por ponto, PDF na escala 1.
    func actualSize() {
        switch target {
        case .none: break
        case .text: setTextScale(1)
        case .image: imageScale = Self.normalized(1, fit: imageFitScale)
        case .pdf:
            pdf?.actualSize()
            pdfScaleDidChange()
        }
    }

    /// Volta ao ajuste da página (foto e PDF) ou ao texto padrão.
    func fit() {
        switch target {
        case .none: break
        case .text: setTextScale(1)
        case .image: imageScale = nil
        case .pdf:
            pdf?.fit()
            pdfScaleDidChange()
        }
    }

    // MARK: Texto

    /// "Ajustar à largura": leva o texto à escala em que a coluna ocupa a largura útil da página.
    func fitTextWidth() {
        guard canFitTextWidth, let scale = fitWidthTextScale else { return }
        setTextScale(scale)
    }

    /// A página mediu de novo a escala exata do ajuste (janela redimensionada, outra página). Arredonda para CIMA no passo de
    /// 0,1, para a coluna chegar à largura útil (ela é cortada nela), e limita à faixa. Só grava quando muda.
    func updateTextFitScale(_ scale: CGFloat?) {
        let stepped = scale.map { exact in
            Self.normalizedTextScale((Double(exact) / Self.textScaleStep - 1e-6).rounded(.up) * Self.textScaleStep)
        }
        if stepped != fitWidthTextScale { fitWidthTextScale = stepped }
    }

    func setTextScale(_ value: Double) {
        let normalized = Self.normalizedTextScale(value)
        guard normalized != textScale else { return }
        textScale = normalized
        defaults.set(normalized, forKey: Self.textScaleKey)
    }

    /// A escala gravada mudou em outra janela: adota sem gravar de novo.
    func adoptStoredTextScale(_ value: Double) {
        let normalized = Self.normalizedTextScale(value)
        if normalized != textScale { textScale = normalized }
    }

    /// Arredonda para o passo de 0,1 (sem acumular erro de ponto flutuante) e limita a 1,0–2,4.
    static func normalizedTextScale(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        let stepped = (value / textScaleStep).rounded() * textScaleStep
        let clamped = min(max(stepped, textScaleRange.lowerBound), textScaleRange.upperBound)
        return (clamped * 10).rounded() / 10
    }

    // MARK: Foto

    /// Clique duplo na foto: alterna entre o ajuste e o tamanho real.
    func toggleImageFitAndActualSize() {
        imageScale = imageScale == nil ? Self.normalized(1, fit: imageFitScale) : nil
    }

    /// Escala da foto durante e ao fim da pinça: a de antes vezes a ampliação do gesto, entre o ajuste e o teto. Quem já está
    /// abaixo do ajuste (100 % de uma foto pequena) não encolhe mais; quem já passou do teto (janela diminuiu) não é puxado.
    func imageScale(forMagnification magnification: CGFloat) -> CGFloat {
        let base = effectiveImageScale
        guard magnification.isFinite, magnification > 0 else { return base }
        return min(max(base * magnification, min(base, imageFitScale)), max(maxImageScale, base))
    }

    /// Fim da pinça: grava a escala já limitada.
    func commitImageMagnification(_ magnification: CGFloat) {
        guard magnification.isFinite, magnification > 0 else { return }
        let scaled = imageScale(forMagnification: magnification)
        guard abs(scaled - effectiveImageScale) > 0.0001 else { return }
        imageScale = Self.normalized(scaled, fit: imageFitScale)
    }

    /// A foto mediu o ajuste de novo (janela redimensionada, outra foto). Só grava quando muda, para não redesenhar à toa.
    func updateImageFitScale(_ scale: CGFloat) {
        guard scale.isFinite, scale > 0, abs(scale - imageFitScale) > 0.0001 else { return }
        imageFitScale = scale
    }

    /// Outra página abriu: a foto começa ajustada.
    func resetImage() {
        imageScale = nil
    }

    private func nextImageScale(up: Bool) -> CGFloat {
        let current = effectiveImageScale
        var next = up ? current * Self.imageStep : current / Self.imageStep
        // Passa pelo tamanho real no caminho: 80 % → 100 % → 125 %, como o Pré-Visualização.
        if up, current < 0.999, next > 1.001 { next = 1 }
        if !up, current > 1.001, next < 0.999 { next = 1 }
        return min(next, maxImageScale)
    }

    /// Escala igual ao ajuste (com folga de 0,1 %) vira `nil`, o próprio ajuste. Abaixo dele só fica o 100 % de uma foto pequena.
    private static func normalized(_ scale: CGFloat, fit: CGFloat) -> CGFloat? {
        abs(scale - fit) <= fit * 0.001 ? nil : scale
    }

    // MARK: PDF

    /// O `PDFKitView` entrega os comandos ao montar; `owner` evita que a saída de um PDF antigo apague os do novo.
    func attachPDF(_ commands: PDFZoomCommands, owner: AnyObject) {
        pdf = commands
        pdfOwner = ObjectIdentifier(owner)
    }

    func pdfScaleDidChange() {
        pdfRevision &+= 1
        if pdfRevision < 0 { pdfRevision = 0 }
    }

    func detachPDF(owner: AnyObject) {
        guard pdfOwner == ObjectIdentifier(owner) else { return }
        pdf = nil
        pdfOwner = nil
    }
}
