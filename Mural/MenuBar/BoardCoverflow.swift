import MuralKit
import SwiftUI

/// A vitrine dos murais da barra de menus: as capas lado a lado, a do centro de frente e as laterais giradas em 3D,
/// cada uma com o reflexo, e o nome do mural do centro embaixo. A capa do mural de onde vem a música que toca ganha um
/// selo animado (``NowPlaying``).
///
/// As contas de posição, giro e transparência são de ``CoverflowGeometry``; aqui só se desenha. A altura é fixa
/// (``height``) para o painel saber de antemão quanto espaço dar.
struct BoardCoverflow: View {
    let entries: [BoardLibraryEntry]
    /// O índice do mural do centro.
    let selection: Int
    /// As capas já prontas. Um mural sem capa aparece como um quadro neutro com o nome.
    let covers: [BoardID: CGImage]
    var geometry = CoverflowGeometry()
    /// `false` desenha sem o gesto de AppKit, que o `ImageRenderer` não sabe desenhar (para fora da tela).
    var isInteractive = true
    /// A música que toca e o mural de onde ela vem; `nil` sem música. A capa desse mural ganha o selo.
    var nowPlaying: NowPlaying? = nil
    /// Clique numa lateral, gesto ou teclado: o índice que passa a ser o do centro.
    let onSelect: (Int) -> Void
    /// Clique na capa do centro.
    let onOpen: (Int) -> Void

    /// De qual mural vem a música e em que fase ela está. O selo e o valor falado da vitrine saem daqui.
    struct NowPlaying: Equatable {
        let boardID: BoardID
        let phase: MusicCardPhase
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A altura da vitrine com a geometria padrão: capa, reflexo, título e subtítulo.
    static let height = totalHeight(for: CoverflowGeometry())

    /// A altura da vitrine para uma geometria: o palco (capa e reflexo), o espaço e o bloco do título.
    static func totalHeight(for geometry: CoverflowGeometry) -> CGFloat {
        stageHeight(for: geometry) + Metrics.captionGap + Metrics.captionHeight
    }

    private static func reflectionHeight(for geometry: CoverflowGeometry) -> CGFloat {
        geometry.coverSize.height * Metrics.reflectionFraction
    }

    private static func stageHeight(for geometry: CoverflowGeometry) -> CGFloat {
        geometry.coverSize.height + Metrics.reflectionSpacing + reflectionHeight(for: geometry)
    }

    private enum Metrics {
        static let cornerRadius: CGFloat = 8
        /// O espaço entre a capa e o reflexo.
        static let reflectionSpacing: CGFloat = 3
        /// A faixa da capa que o reflexo mostra: a mais perto da capa.
        static let reflectionFraction: CGFloat = 0.35
        /// A opacidade do reflexo junto da capa; ele some até ficar transparente na ponta.
        static let reflectionOpacity = 0.28
        static let perspective: CGFloat = 0.5
        static let captionGap: CGFloat = 8
        /// O bloco do título (uma linha) e do subtítulo (uma linha), de altura fixa para a vitrine não mexer.
        static let captionHeight: CGFloat = 36
        static let captionSpacing: CGFloat = 2
        static let captionInset: CGFloat = 24
    }

    /// Uma capa a desenhar. A identidade é a do mural, e não o índice, para a capa seguir o mural se a lista mudar.
    private struct Item: Identifiable {
        let index: Int
        let entry: BoardLibraryEntry

        var id: BoardID { entry.manifest.id }
    }

    var body: some View {
        VStack(spacing: Metrics.captionGap) {
            stage
            caption
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.totalHeight(for: geometry))
        .overlay {
            if isInteractive {
                CoverflowSwipe { step in advance(by: step) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(selectedEntry?.manifest.name ?? "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: advance(by: 1)
            case .decrement: advance(by: -1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Abrir") { onOpen(selection) }
        .accessibilityIdentifier("menu-bar-coverflow")
    }

    /// O rótulo da vitrine: "Murais" e, se a música é do mural do centro, o estado dela. O selo some da acessibilidade (a vitrine
    /// é um elemento só), e o estado não pode ir no valor: no macOS o valor de um elemento assim vira `AXValueDescription`, que
    /// nem os testes de interface leem; o rótulo é `AXDescription`, lido por todos. O valor fica com o nome do mural do centro.
    static func spokenLabel(isPlayingHere: Bool, phase: MusicCardPhase) -> String {
        guard isPlayingHere else { return String(localized: "Murais", comment: "Vitrine de murais da barra de menus") }
        switch phase {
        case .playing:
            return String(localized: "Murais, tocando música", comment: "Vitrine de murais; a música do mural central está tocando")
        case .paused:
            return String(localized: "Murais, música pausada", comment: "Vitrine de murais; a música do mural central está pausada")
        case .loading:
            return String(localized: "Murais, carregando música", comment: "Vitrine de murais; a música do mural central está carregando")
        case .idle: return String(localized: "Murais", comment: "Vitrine de murais da barra de menus")
        }
    }

    private var spokenLabel: String {
        guard let entry = selectedEntry else { return String(localized: "Murais", comment: "Vitrine de murais da barra de menus") }
        return Self.spokenLabel(isPlayingHere: nowPlaying?.boardID == entry.manifest.id, phase: nowPlaying?.phase ?? .idle)
    }

    // MARK: Palco

    private var stage: some View {
        let center = clampedSelection
        let range = geometry.visibleRange(selection: selection, count: entries.count)
        let items = range.map { Item(index: $0, entry: entries[$0]) }
        return ZStack {
            ForEach(items) { item in
                cover(for: item, offset: item.index - center)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.stageHeight(for: geometry), alignment: .top)
        .animation(PanelMotion.animation(.smooth(duration: 0.3), reduceMotion: reduceMotion), value: selection)
    }

    /// A capa e o reflexo de um mural, postos no palco conforme a distância até o centro.
    private func cover(for item: Item, offset d: Int) -> some View {
        let transform = geometry.transform(forOffset: d, reduceMotion: reduceMotion)
        let coverHeight = geometry.coverSize.height
        return VStack(spacing: Metrics.reflectionSpacing) {
            face(of: item.entry, dimming: transform.dimming)
                .overlay(alignment: .bottomTrailing) { nowPlayingBadge(for: item.entry) }
                // O grupo vira uma imagem só antes da sombra: sem ele, o texto do quadro neutro ganha sombra própria.
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
                .contentShape(.rect)
                .onTapGesture {
                    if d == 0 {
                        onOpen(item.index)
                    } else {
                        onSelect(item.index)
                    }
                }
            reflection(of: item.entry, dimming: transform.dimming)
        }
        // As capas encolhem para o chão (o encontro da capa com o reflexo), e não para o meio, para ficarem todas
        // pousadas na mesma linha.
        .scaleEffect(transform.scale, anchor: UnitPoint(x: 0.5, y: coverHeight / Self.stageHeight(for: geometry)))
        .rotation3DEffect(.degrees(transform.angle), axis: (x: 0, y: 1, z: 0), perspective: Metrics.perspective)
        .offset(x: transform.offsetX)
        .zIndex(transform.zIndex)
        .opacity(transform.opacity)
    }

    /// O selo da capa do mural que toca: ondas que se movem tocando e paradas pausado ou carregando. Só desenho, sem
    /// receber clique, para a capa continuar abrindo o mural. O reflexo não leva o selo.
    @ViewBuilder
    private func nowPlayingBadge(for entry: BoardLibraryEntry) -> some View {
        if let nowPlaying, nowPlaying.boardID == entry.manifest.id, nowPlaying.phase != .idle {
            Image(systemName: "waveform")
                .font(.system(size: 12, weight: .semibold))
                .symbolEffect(.variableColor.iterative.reversing, isActive: nowPlaying.phase == .playing && !reduceMotion)
                .frame(width: 26, height: 26)
                .roundCardButtonBackground()
                .padding(6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// A capa: a imagem preenchendo o quadro, ou um quadro neutro com o símbolo e o nome quando ainda não há imagem, sob
    /// o véu escuro de `dimming` (zero na capa do centro).
    private func face(of entry: BoardLibraryEntry, dimming: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
        return ZStack {
            if let image = covers[entry.manifest.id] {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                placeholder(for: entry)
            }
        }
        .frame(width: geometry.coverSize.width, height: geometry.coverSize.height)
        .overlay { Color.black.opacity(dimming) }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 1) }
    }

    private func placeholder(for entry: BoardLibraryEntry) -> some View {
        ZStack {
            Theme.canvas
            VStack(spacing: 6) {
                Image(systemName: "rectangle.on.rectangle")
                    .font(.title2)
                Text(entry.manifest.name)
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
        }
    }

    /// A mesma capa de cabeça para baixo, só a faixa mais perto da capa, que esmaece até sumir.
    private func reflection(of entry: BoardLibraryEntry, dimming: Double) -> some View {
        face(of: entry, dimming: dimming)
            .scaleEffect(y: -1)
            // Virada, a faixa de cima da cópia é a de baixo da capa.
            .frame(height: Self.reflectionHeight(for: geometry), alignment: .top)
            .clipped()
            .mask {
                LinearGradient(
                    colors: [.black.opacity(Metrics.reflectionOpacity), .clear],
                    startPoint: .top,
                    endPoint: .bottom)
            }
            .allowsHitTesting(false)
    }

    // MARK: Título

    private var caption: some View {
        VStack(spacing: Metrics.captionSpacing) {
            if let entry = selectedEntry {
                Text(entry.manifest.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(detail(of: entry))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Metrics.captionInset)
        .frame(height: Metrics.captionHeight, alignment: .top)
    }

    private func detail(of entry: BoardLibraryEntry) -> String {
        switch entry.route {
        case .welcomeDraft:
            String(localized: "Rascunho de exemplo", comment: "Subtítulo do mural de exemplo na vitrine do painel")
        case .library, .saved:
            String(
                localized: "Editado \(entry.manifest.updatedAt.formatted(.relative(presentation: .named)))",
                comment: "Subtítulo de um mural na vitrine do painel; o valor é a data relativa da última edição")
        }
    }

    // MARK: Seleção

    /// A seleção presa à lista: uma seleção velha (um mural que saiu) não derruba a vitrine.
    private var clampedSelection: Int {
        min(max(selection, 0), max(entries.count - 1, 0))
    }

    private var selectedEntry: BoardLibraryEntry? {
        entries.isEmpty ? nil : entries[clampedSelection]
    }

    /// Anda `step` murais a partir da seleção, parando nas pontas; sem mudança, não avisa.
    private func advance(by step: Int) {
        guard !entries.isEmpty else { return }
        let target = min(max(selection + step, 0), entries.count - 1)
        if target != selection {
            onSelect(target)
        }
    }
}
