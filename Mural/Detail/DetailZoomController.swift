import Foundation
import MuralKit
import Observation

/// O que a página aberta deixa ampliar: o texto (nota, lista, lembrete e contato), a foto ou o PDF.
enum DetailZoomTarget: Equatable {
    case none
    case text
    case image
    case pdf

    /// Nota em edição fica de fora: o editor de Markdown usa a fonte monoespaçada do sistema, sem a escala da leitura.
    init(kind: ItemKind, isEditing: Bool) {
        switch kind {
        case .text: self = isEditing ? .none : .text
        case .checklist, .reminder, .contact: self = .text
        case .image: self = .image
        case .pdf: self = .pdf
        case .sticky, .link, .video, .music, .folder: self = .none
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
}

/// Zoom da página do cartão: ⌘= ⌘− ⌘0 e a pílula do alto da página agem aqui enquanto uma página está aberta.
///
/// Uma instância por janela. A escala do texto vale para todas as páginas e fica gravada (`detailTextScale`); o zoom da foto é
/// da página aberta e volta a "ajustar" ao trocar de página; o do PDF é do próprio `PDFView`, que já grava a escala na posição
/// de leitura.
@MainActor
@Observable
final class DetailZoomController {
    static let textScaleKey = "detailTextScale"
    static let textScaleRange: ClosedRange<Double> = 1.0...1.6
    static let textScaleStep = 0.1
    /// Cada ⌘= ou ⌘− na foto multiplica ou divide a escala por este fator.
    static let imageStep: CGFloat = 1.25
    /// Teto da foto: 800 % do tamanho real, ou quatro vezes o ajuste numa foto pequena ampliada.
    static let imageMaxScale: CGFloat = 8

    /// Muda com a página aberta (`RootView`).
    var target: DetailZoomTarget = .none

    /// Multiplicador das fontes da página (1,0 a 1,6).
    private(set) var textScale: Double

    /// Escala da foto em relação ao tamanho real (1 = um pixel por ponto). `nil`: ajustada à página.
    private(set) var imageScale: CGFloat?

    /// Escala da foto ajustada à página, informada pela própria foto a cada mudança de tamanho (`updateImageFitScale`).
    private(set) var imageFitScale: CGFloat = 1

    /// Sobe a cada mudança de escala do PDF, só para a pílula e o menu reavaliarem `canZoomIn` e `canZoomOut`.
    private(set) var pdfRevision = 0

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

    var maxImageScale: CGFloat { max(Self.imageMaxScale, imageFitScale * 4) }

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
        case .image: imageScale != nil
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
        case .pdf: pdf?.zoomIn()
        }
    }

    func zoomOut() {
        switch target {
        case .none: break
        case .text: setTextScale(textScale - Self.textScaleStep)
        case .image: imageScale = Self.normalized(nextImageScale(up: false), fit: imageFitScale)
        case .pdf: pdf?.zoomOut()
        }
    }

    /// ⌘0, Tamanho Real: texto em 100 %, foto com um pixel por ponto, PDF na escala 1.
    func actualSize() {
        switch target {
        case .none: break
        case .text: setTextScale(1)
        case .image: imageScale = 1
        case .pdf: pdf?.actualSize()
        }
    }

    /// Volta ao ajuste da página (foto e PDF) ou ao texto padrão.
    func fit() {
        switch target {
        case .none: break
        case .text: setTextScale(1)
        case .image: imageScale = nil
        case .pdf: pdf?.fit()
        }
    }

    // MARK: Texto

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

    /// Arredonda para o passo de 0,1 (sem acumular erro de ponto flutuante) e limita a 1,0–1,6.
    static func normalizedTextScale(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        let stepped = (value / textScaleStep).rounded() * textScaleStep
        let clamped = min(max(stepped, textScaleRange.lowerBound), textScaleRange.upperBound)
        return (clamped * 10).rounded() / 10
    }

    // MARK: Foto

    /// Clique duplo na foto: alterna entre o ajuste e o tamanho real.
    func toggleImageFitAndActualSize() {
        imageScale = imageScale == nil ? 1 : nil
    }

    /// Fim da pinça: a escala de antes vezes a ampliação do gesto, entre o ajuste e o teto.
    func commitImageMagnification(_ magnification: CGFloat) {
        guard magnification.isFinite, magnification > 0 else { return }
        let scaled = min(max(effectiveImageScale * magnification, imageFitScale), maxImageScale)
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

    /// Menor ou igual ao ajuste vira o próprio ajuste (`nil`): a foto nunca fica menor que a página oferece pelo zoom.
    private static func normalized(_ scale: CGFloat, fit: CGFloat) -> CGFloat? {
        scale <= fit * 1.001 ? nil : scale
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
