import AppKit
import MuralKit
import SwiftUI

/// Foto, vídeo ou PDF: a miniatura recortada com cantos arredondados. Com `previewVideoURL`, o ponteiro parado sobre
/// o cartão toca esse vídeo, mudo e em laço, por cima da miniatura (só onde `hoverVideoPreviewEnabled` está ligado).
struct MediaCard: View {
    let url: URL?
    let kind: ItemKind
    /// Vídeo da prévia. Hoje é o próprio arquivo do cartão de vídeo; uma foto com vídeo junto (Live Photo) passaria o dela.
    var previewVideoURL: URL? = nil
    /// Há faixa de título ou legenda na base do cartão: o selo de vídeo vai para o alto, para não ficar coberto.
    var hasCaptionStrip = false

    @Environment(\.hoverVideoPreviewEnabled) private var previewEnabled
    @Environment(\.cardIsDimmed) private var isDimmed
    @State private var preview = HoverVideoPreviewController()
    @State private var isPreviewReady = false
    /// O ponteiro está sobre o cartão (só escrito quando há vídeo de prévia).
    @State private var isPointerInside = false
    /// A miniatura falhou porque o arquivo sumiu (publicado pela `ThumbnailView`): o cartão esmaece.
    @State private var isTargetMissing = false

    private var isShowingPreview: Bool { preview.player != nil && isPreviewReady }

    private var previewPhase: VideoPreviewPhase {
        preview.player == nil ? .idle : (isPreviewReady ? .ready : .loading)
    }

    var body: some View {
        // O Color.clear define o tamanho; a miniatura preenche e é recortada.
        Color.clear
            .overlay { ThumbnailView(url: url, kind: kind, contentMode: .fill) }
            .overlay {
                if kind == .video, !isShowingPreview {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                }
            }
            .overlay {
                if let player = preview.player {
                    HoverVideoSurface(player: player) { isPreviewReady = $0 }
                        .opacity(isPreviewReady ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: isPreviewReady)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: hasCaptionStrip ? .topLeading : .bottomLeading) {
                if kind == .video { VideoBadge() }
            }
            // O estado da prévia sobe até o cartão, que o diz no valor de acessibilidade; só o vídeo informa.
            .preference(key: VideoPreviewPhaseKey.self, value: kind == .video ? previewPhase : .idle)
            .background {
                if kind == .pdf || kind == .book { ThemeFill(\.paper, in: Rectangle()) }
            }
            .clipShape(Theme.shape(for: kind))
            .cardShadow()
            // O recorte esconde a sobra da miniatura que preenche, mas não a tira do clique, do ponteiro nem da acessibilidade:
            // sem esta forma, uma foto deitada num cartão em pé recebe cliques e arrastos fora do cartão, e o quadro dele na
            // acessibilidade fica do tamanho da foto inteira.
            .contentShape(Theme.shape(for: kind))
            .onPreferenceChange(CardTargetMissingKey.self) { isTargetMissing = $0 }
            .dimmedWhenMissing(isTargetMissing)
            .onHover { inside in
                // Foto e PDF sem vídeo junto não têm prévia: nada a começar nem a parar, e nenhum estado é escrito.
                guard let previewVideoURL else { return }
                isPointerInside = inside
                if inside, previewEnabled, !isDimmed {
                    preview.pointerEntered(previewVideoURL)
                } else {
                    stopPreview()
                }
            }
            .onChange(of: previewEnabled) { _, enabled in if !enabled { stopPreview() } }
            // Vindo de uma pasta, o ponteiro chega ao cartão ainda esmaecido (o foco da pasta sai um pouco depois): a prévia
            // começa quando o esmaecimento acaba, sem exigir que o ponteiro saia e entre de novo.
            .onChange(of: isDimmed) { _, dimmed in
                if dimmed {
                    stopPreview()
                } else if isPointerInside, previewEnabled, let previewVideoURL {
                    preview.pointerEntered(previewVideoURL)
                }
            }
            .onChange(of: previewVideoURL) { stopPreview() }
            .onDisappear { stopPreview() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                stopPreview()
            }
    }

    private func stopPreview() {
        preview.stop()
        isPreviewReady = false
    }
}

/// A fase da prévia de vídeo de um cartão de mídia, lida pelo `CardButton`.
struct VideoPreviewPhaseKey: PreferenceKey {
    static let defaultValue = VideoPreviewPhase.idle
    static func reduce(value: inout VideoPreviewPhase, nextValue: () -> VideoPreviewPhase) {
        let next = nextValue()
        if next != .idle { value = next }
    }
}

/// O selo permanente de vídeo no canto do cartão. Fundo escuro e translúcido, sem material: o ícone central é branco e some
/// sobre um quadro claro, e o material depende de filtro. Só desenho: escondido da acessibilidade, que recebe o tipo
/// ("Vídeo") pelo valor do cartão (`CardAccessibilityValue`).
private struct VideoBadge: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 22)
            .background(Color.black.opacity(0.55), in: .capsule)
            .padding(8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Foto com a sombra do cartão", traits: .fixedLayout(width: 320, height: 260)) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralMediaCard-preview.png")
    let colors = [Color(red: 0.93, green: 0.42, blue: 0.33), Color(red: 0.45, green: 0.22, blue: 0.16)]
    if let data = PreviewImages.png(colors: colors, size: CGSize(width: 600, height: 450)) {
        try? data.write(to: url)
    }
    return HStack(spacing: 30) {
        MediaCard(url: url, kind: .image)
            .frame(width: 140, height: 105)
        MediaCard(url: url, kind: .image)
            .frame(width: 100, height: 130)
    }
    .padding(30)
}
#endif
