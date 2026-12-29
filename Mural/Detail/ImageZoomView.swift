import MuralKit
import SwiftUI

/// A foto da página com zoom: ajustada à página, em tamanho real (um pixel por ponto) ou ampliada pela pinça, por ⌘= e pela
/// pílula. O quadro na página não muda de tamanho: ampliada, a foto rola por dentro dele nos dois sentidos.
///
/// Clique duplo alterna entre o ajuste e o tamanho real. A miniatura de 2.400 pixels fica sempre por baixo; uma versão maior
/// (até 4.096 pixels) só é lida quando o zoom passa do que ela mostra com nitidez, e aparece por cima quando fica pronta.
struct ImageZoomView: View {
    let url: URL?
    let title: String
    /// Tamanho da foto ajustada à página (`ReadingLayout.imageSize`).
    let fitSize: CGSize
    /// Largura e altura da foto em pixels; sem metadados, a do ajuste.
    let pixelSize: CGSize
    let zoom: DetailZoomController
    let analysis: ImageDetailAnalysis
    let canCreate: Bool

    @GestureState private var pinch: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    /// Lado maior da miniatura que fica sempre por baixo.
    static let baseMaxPixelSize = 2400
    /// Teto da versão grande: 4.096 × 3.072 em RGBA são uns 50 MB, o bastante para uma foto por vez.
    private static let detailMaxPixelSize = 4096

    private var fitScale: CGFloat {
        guard pixelSize.width > 0 else { return 1 }
        return fitSize.width / pixelSize.width
    }

    /// Tamanho mostrado agora, com a pinça em andamento.
    private var displayedSize: CGSize {
        let scale = zoom.imageScale(forMagnification: pinch)
        return CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)
    }

    /// A versão grande só vale a pena quando a tela mostra mais pixels do que a miniatura tem.
    private var needsDetail: Bool {
        let longestPixels = max(pixelSize.width, pixelSize.height)
        let shownPixels = max(displayedSize.width, displayedSize.height) * displayScale
        return longestPixels > CGFloat(Self.baseMaxPixelSize) && shownPixels > CGFloat(Self.baseMaxPixelSize)
    }

    var body: some View {
        let shown = displayedSize
        ScrollView([.horizontal, .vertical]) {
            photo
                .frame(width: shown.width, height: shown.height)
                .overlay {
                    if let result = analysis.result {
                        ImageAnalysisOverlay(state: analysis, result: result, canCreate: canCreate)
                    }
                }
                // O elemento de acessibilidade da foto é uma camada transparente do mesmo tamanho, não um grupo em volta dela:
                // assim o VoiceOver lê um item só, com nome e valor, e aplica o ajuste (para cima e para baixo) nele mesmo.
                // A prévia por baixo é decorativa e o "Tentar novamente" de uma falha segue alcançável por conta própria.
                .overlay {
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel(title)
                        .accessibilityIdentifier("detail-image")
                        .accessibilityValue(Text(zoom.effectiveImageScale, format: .percent.precision(.fractionLength(0))))
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: zoom.zoomIn()
                            case .decrement: zoom.zoomOut()
                            @unknown default: break
                            }
                        }
                        .accessibilityAction(named: "Alternar entre ajustar e tamanho real") {
                            zoom.toggleImageFitAndActualSize()
                        }
                        .allowsHitTesting(false)
                }
                // Menor que o quadro (100 % de uma foto pequena), fica no centro.
                .frame(minWidth: fitSize.width, minHeight: fitSize.height)
        }
        .scrollDisabled(zoom.imageScale == nil && pinch == 1)
        .scrollIndicators(zoom.imageScale == nil ? .hidden : .automatic)
        .defaultScrollAnchor(.center)
        .frame(width: fitSize.width, height: fitSize.height)
        .contentShape(.rect)
        .gesture(
            MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { zoom.commitImageMagnification($0.magnification) }
        )
        .gesture(
            TapGesture(count: 2).onEnded {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { zoom.toggleImageFitAndActualSize() }
            }, isEnabled: !analysis.isActive
        )
        .onChange(of: fitScale, initial: true) { _, scale in zoom.updateImageFitScale(scale) }
    }

    private var photo: some View {
        ZStack {
            ThumbnailView(url: url, kind: .image, maxPixelSize: Self.baseMaxPixelSize, contentMode: .fit, showsRetry: true)
            if needsDetail {
                ThumbnailView(
                    url: url, kind: .image,
                    maxPixelSize: min(Int(max(pixelSize.width, pixelSize.height)), Self.detailMaxPixelSize),
                    contentMode: .fit, showsPlaceholder: false)
            }
        }
    }
}
