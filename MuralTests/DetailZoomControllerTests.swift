import AppKit
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Zoom da página do cartão: passos, limites, volta ao padrão e a escala gravada do texto.
/// Cada teste usa um domínio de preferências próprio, apagado no fim.
@MainActor
@Suite("Zoom da página do cartão")
final class DetailZoomControllerTests {
    private let suiteName = "DetailZoomControllerTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func controller(_ target: DetailZoomTarget) -> DetailZoomController {
        let zoom = DetailZoomController(defaults: defaults)
        zoom.target = target
        return zoom
    }

    private func isClose(_ value: CGFloat?, _ expected: CGFloat) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < 0.0001
    }

    @Test("O alvo do zoom segue o tipo do cartão; a nota e o post-it em edição também têm zoom da letra")
    func targetFollowsKindAndEditing() {
        #expect(DetailZoomTarget(kind: .text, isEditing: false) == .text)
        #expect(DetailZoomTarget(kind: .text, isEditing: true) == .text)
        #expect(DetailZoomTarget(kind: .sticky, isEditing: true) == .text)
        for kind in [ItemKind.checklist, .reminder, .contact, .book] {
            #expect(DetailZoomTarget(kind: kind, isEditing: false) == .text)
        }
        #expect(DetailZoomTarget(kind: .image, isEditing: false) == .image)
        #expect(DetailZoomTarget(kind: .pdf, isEditing: false) == .pdf)
        for kind in [ItemKind.sticky, .link, .video, .music, .folder] {
            #expect(DetailZoomTarget(kind: kind, isEditing: false) == .none)
        }
    }

    @Test("Com a nota em edição o controlador dá zoom na letra e grava a mesma escala")
    func editingNoteZoomsText() {
        let zoom = controller(DetailZoomTarget(kind: .text, isEditing: true))
        #expect(zoom.canZoomIn)
        zoom.zoomIn()
        zoom.zoomIn()
        #expect(zoom.textScale == 1.2)
        #expect(defaults.double(forKey: DetailZoomController.textScaleKey) == 1.2)
    }

    @Test("Texto anda de 0,1 em 0,1 entre 1,0 e 2,4, sem erro acumulado")
    func textStepsWithinLimits() {
        let zoom = controller(.text)
        #expect(zoom.textScale == 1)
        #expect(!zoom.canZoomOut)
        zoom.zoomOut()
        #expect(zoom.textScale == 1)
        for expected in [1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 2.0, 2.1, 2.2, 2.3, 2.4] {
            zoom.zoomIn()
            #expect(zoom.textScale == expected)
        }
        #expect(!zoom.canZoomIn)
        zoom.zoomIn()
        #expect(zoom.textScale == 2.4)
        zoom.zoomOut()
        #expect(zoom.textScale == 2.3)
    }

    @Test("⌘0 volta o texto a 100 % e a escala fica gravada para as outras janelas")
    func actualSizeResetsTextAndPersists() {
        let zoom = controller(.text)
        zoom.zoomIn()
        zoom.zoomIn()
        #expect(defaults.double(forKey: DetailZoomController.textScaleKey) == 1.2)
        #expect(DetailZoomController(defaults: defaults).textScale == 1.2)
        zoom.actualSize()
        #expect(zoom.textScale == 1)
        #expect(defaults.double(forKey: DetailZoomController.textScaleKey) == 1)
    }

    @Test("Escala gravada fora do intervalo ou fora do passo é corrigida")
    func storedTextScaleIsNormalized() {
        defaults.set(3.7, forKey: DetailZoomController.textScaleKey)
        #expect(DetailZoomController(defaults: defaults).textScale == 2.4)
        // A escala de antes (o teto era 1,6) continua valendo.
        defaults.set(1.6, forKey: DetailZoomController.textScaleKey)
        #expect(DetailZoomController(defaults: defaults).textScale == 1.6)
        defaults.set(1.23, forKey: DetailZoomController.textScaleKey)
        #expect(DetailZoomController(defaults: defaults).textScale == 1.2)
        defaults.set(Double.nan, forKey: DetailZoomController.textScaleKey)
        #expect(DetailZoomController(defaults: defaults).textScale == 1)
        let zoom = controller(.text)
        zoom.adoptStoredTextScale(1.4)
        #expect(zoom.textScale == 1.4)
    }

    @Test("Sem página com zoom, os comandos não fazem nada")
    func commandsDoNothingWithoutTarget() {
        let zoom = controller(.none)
        #expect(!zoom.canZoomIn)
        #expect(!zoom.canZoomOut)
        zoom.zoomIn()
        zoom.actualSize()
        #expect(zoom.textScale == 1)
        #expect(zoom.imageScale == nil)
    }

    @Test("Foto: passos de 1,25, passando pelo tamanho real, e volta ao ajuste")
    func imageZoomSteps() {
        let zoom = controller(.image)
        zoom.updateImageFitScale(0.5)
        #expect(zoom.imageScale == nil)
        #expect(!zoom.canZoomOut)
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 0.625))
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 0.78125))
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 0.9765625))
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 1), "passa pelo tamanho real em vez de pular para 122 %")
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 1.25))
        zoom.zoomOut()
        #expect(isClose(zoom.imageScale, 1))
        zoom.fit()
        #expect(zoom.imageScale == nil)
        zoom.actualSize()
        #expect(zoom.imageScale == 1)
        for _ in 0..<6 { zoom.zoomOut() }
        #expect(zoom.imageScale == nil, "afastar abaixo do ajuste volta ao ajuste")
    }

    @Test("Foto: o zoom para no teto")
    func imageZoomStopsAtMaximum() {
        let zoom = controller(.image)
        zoom.updateImageFitScale(0.5)
        for _ in 0..<40 { zoom.zoomIn() }
        #expect(zoom.imageScale == DetailZoomController.imageMaxScale)
        #expect(!zoom.canZoomIn)
        // Foto pequena já ampliada além de 800 % no ajuste: o teto passa a ser quatro vezes o ajuste.
        zoom.resetImage()
        zoom.updateImageFitScale(15)
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, 18.75))
        #expect(zoom.maxImageScale == 60)
    }

    @Test("Foto: clique duplo alterna ajuste e tamanho real; a pinça fica entre o ajuste e o teto")
    func doubleClickAndPinch() {
        let zoom = controller(.image)
        zoom.updateImageFitScale(0.4)
        zoom.toggleImageFitAndActualSize()
        #expect(zoom.imageScale == 1)
        zoom.toggleImageFitAndActualSize()
        #expect(zoom.imageScale == nil)
        zoom.commitImageMagnification(2)
        #expect(isClose(zoom.imageScale, 0.8))
        zoom.commitImageMagnification(0.1)
        #expect(zoom.imageScale == nil, "a pinça não deixa a foto menor que o ajuste")
        zoom.commitImageMagnification(1000)
        #expect(zoom.imageScale == DetailZoomController.imageMaxScale)
        zoom.commitImageMagnification(.nan)
        #expect(zoom.imageScale == DetailZoomController.imageMaxScale, "ampliação inválida é ignorada")
        zoom.resetImage()
        #expect(zoom.imageScale == nil)
    }

    @Test("Ajustar à largura: leva o texto à escala do ajuste, arredondada para cima, e se apaga quando já está ajustado")
    func fitTextWidthTogglesWithTheFitScale() {
        let zoom = controller(.text)
        #expect(!zoom.canFitTextWidth, "a página ainda não informou o ajuste")
        zoom.fitTextWidth()
        #expect(zoom.textScale == 1)

        // 1.160 ÷ 719,2 = 1,6129: o passo de 0,1 acima é 1,7, onde a coluna chega à largura útil.
        zoom.updateTextFitScale(1.6129)
        #expect(zoom.fitWidthTextScale == 1.7)
        #expect(zoom.canFitTextWidth)
        zoom.fitTextWidth()
        #expect(zoom.textScale == 1.7)
        #expect(!zoom.canFitTextWidth, "já ajustado")
        #expect(defaults.double(forKey: DetailZoomController.textScaleKey) == 1.7)

        zoom.zoomIn()
        #expect(zoom.canFitTextWidth, "saiu do ajuste")
        zoom.fitTextWidth()
        #expect(zoom.textScale == 1.7, "volta ao ajuste")
        zoom.actualSize()
        #expect(zoom.textScale == 1)
        #expect(zoom.canFitTextWidth)

        // Janela redimensionada: a página informa o ajuste novo.
        zoom.updateTextFitScale(2.0)
        #expect(zoom.fitWidthTextScale == 2.0)
        zoom.updateTextFitScale(nil)
        #expect(!zoom.canFitTextWidth, "página sem coluna de texto")
    }

    @Test("Ajustar à largura: ajuste exato fica no passo, abaixo de 1 vale 1 e acima de 2,4 vale o teto")
    func fitTextWidthIsClampedToTheRange() {
        let zoom = controller(.text)
        zoom.updateTextFitScale(1.6)
        #expect(zoom.fitWidthTextScale == 1.6, "sem subir um passo à toa")
        zoom.updateTextFitScale(1.61)
        #expect(zoom.fitWidthTextScale == 1.7)

        // Janela estreita: a coluna de antes já passa da largura, nada a ajustar em escala 1.
        zoom.updateTextFitScale(0.8)
        #expect(zoom.fitWidthTextScale == 1)
        #expect(!zoom.canFitTextWidth)

        // Janela de 5.120 pt: o ajuste pediria 4,58; vale o teto, e lá o botão se apaga.
        zoom.updateTextFitScale(4.58)
        #expect(zoom.fitWidthTextScale == 2.4)
        #expect(zoom.canFitTextWidth)
        zoom.fitTextWidth()
        #expect(zoom.textScale == 2.4)
        #expect(!zoom.canFitTextWidth, "no teto")
        #expect(!zoom.canZoomIn)
    }

    @Test("Ajustar à largura só vale na página de texto")
    func fitTextWidthIgnoresOtherTargets() {
        for target in [DetailZoomTarget.none, .image, .pdf] {
            let zoom = controller(target)
            zoom.updateTextFitScale(1.6)
            #expect(!zoom.canFitTextWidth)
            zoom.fitTextWidth()
            #expect(zoom.textScale == 1)
        }
    }

    @Test("PDF: o quadro só ocupa a largura útil toda com zoom manual")
    func pdfFrameFollowsManualZoom() {
        let zoom = controller(.pdf)
        #expect(zoom.pdfIsFitted, "sem PDF montado vale ajustado")
        var fitted = true
        let owner = NSObject()
        zoom.attachPDF(
            PDFZoomCommands(
                zoomIn: { fitted = false }, zoomOut: { fitted = false }, fit: { fitted = true },
                actualSize: { fitted = false }, isFitted: { fitted }),
            owner: owner)
        #expect(zoom.pdfIsFitted)
        zoom.zoomIn()
        #expect(!zoom.pdfIsFitted, "o comando reavalia o estado sem esperar a mudança de escala")
        zoom.fit()
        #expect(zoom.pdfIsFitted)
        zoom.actualSize()
        #expect(!zoom.pdfIsFitted)
        zoom.detachPDF(owner: owner)
        #expect(zoom.pdfIsFitted)
    }

    @Test("PDF: os comandos vão só para o PDF montado")
    func pdfCommandsGoToAttachedViewOnly() {
        let zoom = controller(.pdf)
        var calls: [String] = []
        let owner = NSObject()
        let commands = PDFZoomCommands(
            zoomIn: { calls.append("in") }, zoomOut: { calls.append("out") }, fit: { calls.append("fit") },
            actualSize: { calls.append("actual") })
        zoom.zoomIn()
        #expect(calls.isEmpty, "sem PDF montado, nada acontece")
        zoom.attachPDF(commands, owner: owner)
        zoom.zoomIn()
        zoom.zoomOut()
        zoom.actualSize()
        zoom.fit()
        #expect(calls == ["in", "out", "actual", "fit"])
        zoom.detachPDF(owner: NSObject())
        zoom.zoomIn()
        #expect(calls.count == 5, "a saída de outro PDF não apaga os comandos do atual")
        zoom.detachPDF(owner: owner)
        zoom.zoomIn()
        #expect(calls.count == 5)
    }

    @Test("Mudar a escala do texto mantém o mesmo trecho no alto da página")
    func textScaleAnchorKeepsProportionalPosition() {
        var anchor = TextScaleAnchor()
        // Primeira medida: só anota a escala.
        #expect(anchor.update(scale: 1, oldVisibleMinY: 250, oldContentHeight: 1000, newContentHeight: 1000) == nil)
        // Mesma escala, conteúdo mudou (uma dobra abriu): não é zoom, nada a rolar.
        #expect(anchor.update(scale: 1, oldVisibleMinY: 250, oldContentHeight: 1000, newContentHeight: 1200) == nil)
        // A escala mudou, mas a altura ainda não: espera.
        #expect(anchor.update(scale: 1.2, oldVisibleMinY: 250, oldContentHeight: 1000, newContentHeight: 1000) == nil)
        // Altura nova chegou: o mesmo quarto do texto fica no alto.
        #expect(anchor.update(scale: 1.2, oldVisibleMinY: 250, oldContentHeight: 1000, newContentHeight: 1200) == 300)
        #expect(anchor.update(scale: 1.2, oldVisibleMinY: 300, oldContentHeight: 1200, newContentHeight: 1400) == nil, "uma vez só")
        // O recuo elástico do topo conta como zero.
        #expect(anchor.update(scale: 1.1, oldVisibleMinY: -40, oldContentHeight: 800, newContentHeight: 700) == 0)
        // Sem conteúdo medido, não há âncora.
        #expect(anchor.update(scale: 1.3, oldVisibleMinY: 100, oldContentHeight: 0, newContentHeight: 900) == nil)
    }

    @Test("PDF: os limites do zoom seguem os do PDFView e reavaliam a cada mudança de escala")
    func pdfLimitsFollowTheView() {
        let zoom = controller(.pdf)
        #expect(!zoom.canZoomIn, "sem PDF montado")
        var allowIn = true
        var allowOut = false
        let owner = NSObject()
        zoom.attachPDF(
            PDFZoomCommands(
                zoomIn: {}, zoomOut: {}, fit: {}, actualSize: {},
                canZoomIn: { allowIn }, canZoomOut: { allowOut }),
            owner: owner)
        #expect(zoom.canZoomIn)
        #expect(!zoom.canZoomOut)
        allowIn = false
        allowOut = true
        zoom.pdfScaleDidChange()
        #expect(!zoom.canZoomIn)
        #expect(zoom.canZoomOut)
    }

    @Test("PDF reaberto: ajuste automático volta ao ajuste; escala fixa continua fixa")
    func pdfRestorationRespectsAutoFit() {
        let range: ClosedRange<CGFloat> = 0.25...5
        // Gravado no ajuste (mesmo com a janela de outro tamanho): volta ao ajuste.
        #expect(PDFScaleRestoration.resolve(savedScale: 0.8, isAutoFit: true, fitScale: 1.4, range: range) == .autoFit)
        // Gravado com zoom do usuário: fica fixo, limitado ao intervalo.
        #expect(PDFScaleRestoration.resolve(savedScale: 2, isAutoFit: false, fitScale: 2, range: range) == .fixed(2))
        #expect(PDFScaleRestoration.resolve(savedScale: 9, isAutoFit: false, fitScale: 1, range: range) == .fixed(5))
        // Formato antigo: só é ajuste se coincide com o ajuste atual.
        #expect(PDFScaleRestoration.resolve(savedScale: 1.003, isAutoFit: nil, fitScale: 1, range: range) == .autoFit)
        #expect(PDFScaleRestoration.resolve(savedScale: 1.5, isAutoFit: nil, fitScale: 1, range: range) == .fixed(1.5))
        #expect(PDFScaleRestoration.resolve(savedScale: .nan, isAutoFit: false, fitScale: 1.2, range: range) == .fixed(1.2))
    }

    /// Escala de ajuste que a página dá a uma foto de `pixels` numa janela de `window` pontos.
    private func fitScale(pixels: CGSize, window: CGSize) -> CGFloat {
        let layout = ReadingLayout(pageSize: window)
        return layout.imageSize(aspectRatio: pixels.width / pixels.height).width / pixels.width
    }

    @Test("Foto pequena (400×300 em 1240×800): 100 % fica abaixo do ajuste e afastar nunca amplia")
    func smallPhotoZoomOutNeverEnlarges() {
        let fit = fitScale(pixels: CGSize(width: 400, height: 300), window: CGSize(width: 1240, height: 800))
        #expect(fit > 1.5, "a foto é ampliada para caber na página")
        let zoom = controller(.image)
        zoom.updateImageFitScale(fit)
        #expect(!zoom.canZoomOut, "no ajuste não há para onde afastar")
        zoom.actualSize()
        #expect(zoom.imageScale == 1, "100 % fica abaixo do ajuste")
        #expect(zoom.effectiveImageScale < zoom.imageFitScale)
        #expect(!zoom.canZoomOut)
        zoom.zoomOut()
        #expect(zoom.imageScale == 1, "afastar abaixo do ajuste não faz nada, em vez de ampliar até o ajuste")
        zoom.fit()
        zoom.zoomIn()
        #expect(isClose(zoom.imageScale, fit * 1.25))
        zoom.zoomOut()
        #expect(zoom.imageScale == nil)
    }

    @Test("Foto: a pinça é limitada durante o gesto, não só ao soltar")
    func pinchIsClampedWhileDragging() {
        let zoom = controller(.image)
        zoom.updateImageFitScale(0.5)
        #expect(isClose(zoom.imageScale(forMagnification: 0.1), 0.5), "não passa do ajuste para baixo")
        #expect(isClose(zoom.imageScale(forMagnification: 1000), zoom.maxImageScale), "nem do teto para cima")
        #expect(isClose(zoom.imageScale(forMagnification: .nan), 0.5), "valor inválido não muda nada")
        // Foto pequena em 100 %: abaixo do ajuste, a pinça para dentro não encolhe mais.
        zoom.updateImageFitScale(1.7)
        zoom.actualSize()
        #expect(isClose(zoom.imageScale(forMagnification: 0.5), 1))
        zoom.commitImageMagnification(0.5)
        #expect(zoom.imageScale == 1)
    }

    @Test("Foto: o teto também é limitado em pontos (20 × o quadro)")
    func ceilingIsLimitedInPoints() {
        let zoom = controller(.image)
        // Foto enorme ajustada a 5 %: 800 % pediria um quadro 160 vezes maior que a área visível.
        zoom.updateImageFitScale(0.05)
        #expect(zoom.maxImageScale == 1, "o tamanho real continua alcançável")
        zoom.updateImageFitScale(0.2)
        #expect(isClose(zoom.maxImageScale, 4))
        // Proporções 10:1 e 1:10 numa janela comum chegam a um teto finito e coerente.
        for pixels in [CGSize(width: 8000, height: 800), CGSize(width: 800, height: 8000)] {
            let fit = fitScale(pixels: pixels, window: CGSize(width: 1240, height: 800))
            zoom.updateImageFitScale(fit)
            #expect(zoom.maxImageScale >= 1)
            #expect(zoom.maxImageScale <= max(1, fit * DetailZoomController.imageMaxFrameFactor) + 0.0001)
        }
    }

    @Test("Foto: janela mínima não deixa a foto sem tamanho")
    func minimumPageKeepsPhotoVisible() {
        let layout = ReadingLayout(pageSize: CGSize(width: 300, height: 400))
        let size = layout.imageSize(aspectRatio: 1.5)
        #expect(size.width >= ReadingLayout.minImageWidth)
        #expect(!layout.showsMetadataColumn)
        let fit = size.width / 600
        let zoom = controller(.image)
        zoom.updateImageFitScale(fit)
        zoom.zoomIn()
        #expect(zoom.imageScale != nil)
    }

    // MARK: Pílula e etiquetas

    @Test("A reserva da fileira de etiquetas segue a largura da pílula e nunca fica abaixo da de antes")
    func tagsReserveFollowsThePillWidth() {
        #expect(DetailZoomController.tagsTrailingReserve(pillWidth: 0) == 190)
        #expect(DetailZoomController.tagsTrailingReserve(pillWidth: 160) == 190)
        // PDF (+120 pt) e livro (+230 pt) a mais que a nota: a reserva cresce junto, com 24 pt de margem e respiro.
        #expect(DetailZoomController.tagsTrailingReserve(pillWidth: 310) == 334)
        #expect(DetailZoomController.tagsTrailingReserve(pillWidth: 420) == 444)
        for width in stride(from: CGFloat(0), through: 600, by: 37) {
            #expect(DetailZoomController.tagsTrailingReserve(pillWidth: width) >= width + DetailZoomController.tagsPillGap)
        }
    }

    @Test("A largura informada pela pílula é arredondada, aceita zerar e ignora valor que não é número")
    func pillWidthIsRoundedAndSanitised() {
        let zoom = controller(.pdf)
        #expect(zoom.pillWidth == 0)
        zoom.updatePillWidth(310.4)
        #expect(zoom.pillWidth == 310)
        zoom.updatePillWidth(.nan)
        #expect(zoom.pillWidth == 0)
        zoom.updatePillWidth(-5)
        #expect(zoom.pillWidth == 0)
        zoom.updatePillWidth(.infinity)
        #expect(zoom.pillWidth == 0)
    }

    @Test("O zero da pílula antiga não apaga a medida da pílula nova de mesma largura, mas o da dona zera")
    func oldPillDisappearingKeepsNewPillWidth() {
        let zoom = controller(.pdf)
        let old = UUID()
        let new = UUID()
        zoom.updatePillWidth(310, owner: old)
        zoom.updatePillWidth(310, owner: new)
        zoom.clearPillWidth(owner: old)
        #expect(zoom.pillWidth == 310)
        zoom.clearPillWidth(owner: new)
        #expect(zoom.pillWidth == 0)
    }

    @Test("A pílula de verdade informa a própria largura ao zoom, e ela passa dos 190 pt que as etiquetas reservavam")
    func pillReportsItsRealWidth() async throws {
        let zoom = controller(.pdf)
        zoom.progress.publish(.page(1, pages: 3), owner: UUID())
        let host = NSHostingView(rootView: DetailZoomPill(zoom: zoom, reading: ReadingTools()))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 900, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }

        await waitUntil("a pílula informar a largura") { zoom.pillWidth > 0 }

        #expect(abs(zoom.pillWidth - host.fittingSize.width) <= 14, "medida \(zoom.pillWidth) × ideal \(host.fittingSize.width)")
        #expect(zoom.pillWidth > 190 - DetailZoomController.tagsPillGap, "a reserva fixa de 190 pt já não bastava: \(zoom.pillWidth)")
        #expect(DetailZoomController.tagsTrailingReserve(pillWidth: zoom.pillWidth) >= zoom.pillWidth + 24)
    }

    @Test("A reserva à esquerda das etiquetas acompanha a largura do botão Voltar e nunca cai abaixo de 100 pt")
    func tagsLeadingReserveFollowsBackButtonWidth() {
        #expect(DetailZoomController.tagsLeadingReserve(backButtonWidth: 0) == 100)
        #expect(DetailZoomController.tagsLeadingReserve(backButtonWidth: 70) == 100)
        #expect(DetailZoomController.tagsLeadingReserve(backButtonWidth: 96) == 120)
        #expect(DetailZoomController.tagsLeadingReserve(backButtonWidth: 160) == 184)

        let zoom = controller(.text)
        #expect(zoom.backButtonWidth == 0)
        zoom.updateBackButtonWidth(95.6)
        #expect(zoom.backButtonWidth == 96)
        zoom.updateBackButtonWidth(.nan)
        #expect(zoom.backButtonWidth == 0)
    }
}
