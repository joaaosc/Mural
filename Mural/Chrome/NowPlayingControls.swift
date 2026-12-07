import SwiftUI

/// A fileira de controles: aleatório, anterior, tocar/pausar, próxima e repetir.
///
/// Serve ao cartão expandido, que passa os identificadores e o tamanho.
struct NowPlayingControls: View {
    /// Os identificadores de acessibilidade de cada botão.
    struct IDs {
        let shuffle: String
        let previous: String
        let playPause: String
        let next: String
        let repeatMode: String
    }

    let summary: NowPlayingSummary
    let actions: NowPlayingActions
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    let ids: IDs
    /// Largura de cada botão; o tocar/pausar é um pouco maior.
    var buttonWidth: CGFloat = 40

    var body: some View {
        HStack(spacing: 0) {
            shuffleButton
            button(
                String(localized: "Faixa anterior", comment: "Ajuda do controle de música anterior"), symbol: "backward.fill",
                id: ids.previous, isEnabled: summary.canSkipBackward,
                action: actions.previous)
            playPauseButton
            button(
                String(localized: "Próxima faixa", comment: "Ajuda do controle de próxima música"), symbol: "forward.fill", id: ids.next,
                action: actions.next)
            repeatButton
        }
        .font(.body.weight(.medium))
    }

    private var shuffleButton: some View {
        let isOn = summary.shuffle == .songs
        return Button(action: actions.toggleShuffle) {
            Label("Aleatório", systemImage: "shuffle")
                .labelStyle(.iconOnly)
                .symbolVariant(isOn && differentiateWithoutColor ? .fill : .none)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: buttonWidth, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(summary.shuffle == nil)
        .help("Aleatório")
        .accessibilityLabel("Aleatório")
        .accessibilityValue(isOn ? String(localized: "Ligado") : String(localized: "Desligado"))
        .accessibilityIdentifier(ids.shuffle)
    }

    private var repeatButton: some View {
        let mode = summary.repeatMode ?? MusicRepeat.none
        return Button(action: actions.cycleRepeat) {
            Label("Repetir", systemImage: mode == .one ? "repeat.1" : "repeat")
                .labelStyle(.iconOnly)
                .symbolVariant(mode != .none && differentiateWithoutColor ? .fill : .none)
                .foregroundStyle(mode == .none ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                .frame(width: buttonWidth, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(summary.repeatMode == nil)
        .help("Repetir")
        .accessibilityLabel("Repetir")
        .accessibilityValue(modeValue)
        .accessibilityIdentifier(ids.repeatMode)
    }

    private var modeValue: String {
        switch summary.repeatMode ?? MusicRepeat.none {
        case .none: String(localized: "Desligado", comment: "Modo de repetição desligado")
        case .all: String(localized: "Tudo", comment: "Modo para repetir todas as músicas")
        case .one: String(localized: "Uma faixa", comment: "Modo para repetir uma música")
        }
    }

    private var playPauseButton: some View {
        let isLoading = summary.phase == .loading
        let title =
            isLoading
            ? String(localized: "Carregando", comment: "Estado do controle de reprodução")
            : (summary.phase == .playing
                ? String(localized: "Pausar", comment: "Ação de pausar a música")
                : String(localized: "Tocar", comment: "Ação de tocar a música"))
        return Button(action: actions.playPause) {
            Group {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Label(title, systemImage: summary.phase == .playing ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly)
                        .font(.title2)
                }
            }
            .frame(width: buttonWidth + 8, height: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(isLoading)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier(ids.playPause)
    }

    private func button(
        _ title: String, symbol: String, id: String, isEnabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: buttonWidth, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!isEnabled)
        .help(title)
        .accessibilityIdentifier(id)
    }
}
