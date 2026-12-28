import Foundation
import SwiftUI

/// Página 4: três pilares locais do Buvard (arquivos no Mac, ecossistema macOS e rede sob controle) sobre a atmosfera viva da
/// paleta escolhida — clicar em qualquer paleta transforma o fundo do palco na hora, sem sair das boas-vindas.
struct WelcomePrivacyDemo: View {
    private static let presets = ThemePalette.allCases.filter { $0 != .custom }
    private static let rowSize = 7
    private static let rows = stride(from: 0, to: presets.count, by: rowSize).map {
        Array(presets[$0..<min($0 + rowSize, presets.count)])
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let store = ThemeStore.shared
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                pillar(
                    "internaldrive",
                    title: String(localized: "Murais no seu Mac"),
                    text: String(localized: "Salvos localmente, mesmo sem internet. Envie cópias .buvard quando quiser."))
                pillar(
                    "command",
                    title: String(localized: "Feito para o Mac", comment: "Título do pilar de integração macOS nas boas-vindas"),
                    text: String(
                        localized: "Busca ⌥⌘F até dentro de PDFs e livros, painel na barra de menus e Editor dedicado.",
                        comment: "Texto do pilar de integração macOS nas boas-vindas"))
                pillar(
                    "hand.raised",
                    title: String(localized: "Conteúdo da internet"),
                    text: String(localized: "Prévias de links, mapas, livros, música e tempo consultam serviços online."))
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                Text("Escolha um tema, se quiser")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                VStack(spacing: 8) {
                    ForEach(Self.rows, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(row) { palette in
                                swatch(palette, isSelected: store.defaultPalette == palette) {
                                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                                        store.defaultPalette = palette
                                    }
                                }
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Tema")
                .accessibilityIdentifier("welcome-theme")
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 48)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { WelcomeDefaultStageBackdrop() }
        .overlay { WelcomeStageBlend(height: 28).allowsHitTesting(false) }
    }

    private func pillar(_ symbol: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .frame(height: 22, alignment: .center)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Cartão de conteúdo usa superfície semântica opaca em view-folha — nunca Liquid Glass no conteúdo.
        .background { WelcomePaperSurface() }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.75)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(text)")
    }

    private func swatch(_ palette: ThemePalette, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                PaletteThumbnail(colors: palette.colors, isSelected: isSelected, height: 34)
                Text(palette.title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tema \(palette.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("welcome-theme-\(palette.rawValue)")
    }
}

/// Fundo opaco do cartão de pilar em uma view-folha: acompanha `defaultPalette` ao vivo mesmo com mural de tema próprio aberto.
private struct WelcomePaperSurface: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous)
            .fill(ThemeStore.shared.defaultColors.paper)
    }
}
