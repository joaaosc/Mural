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

    @GestureState private var pinch: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    /// Lado maior da miniatura que fica sempre por baixo.
    private static let baseMaxPixelSize = 2400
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
                // Contêiner com o nome da foto: a miniatura por dentro é decorativa, e o "Tentar novamente" de uma falha
                // continua alcançável pela leitura de tela. O quadro dele é o da foto ampliada.
                .accessibilityElement(children: .contain)
                .accessibilityLabel(title)
                .accessibilityIdentifier("detail-image")
                // Com o VoiceOver: o zoom é lido como valor e muda com os gestos de ajuste (para cima e para baixo).
                .accessibilityValue(Text(zoom.effectiveImageScale, format: .percent.precision(.fractionLength(0))))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: zoom.zoomIn()
                    case .decrement: zoom.zoomOut()
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: "Alternar entre ajustar e tamanho real") { zoom.toggleImageFitAndActualSize() }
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
        .onTapGesture(count: 2) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { zoom.toggleImageFitAndActualSize() }
        }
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
