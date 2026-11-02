import SwiftUI

/// O seletor de paleta: um botão de rádio por paleta, com três amostras (mural, página e papel) ao lado do nome. Serve aos
/// Ajustes (paleta padrão) e ao popover da barra (tema do mural da frente); cada um passa a sua seleção e o prefixo dos
/// identificadores de acessibilidade.
struct ThemePalettePicker: View {
    @Binding var selection: ThemePalette
    var identifierPrefix = "settings-theme"

    var body: some View {
        Picker("Tema", selection: $selection) {
            ForEach(ThemePalette.allCases) { palette in
                HStack(spacing: 8) {
                    swatches(for: palette)
                    Text(palette.title)
                }
                .tag(palette)
                .accessibilityIdentifier("\(identifierPrefix)-\(palette.rawValue)")
            }
        }
        .pickerStyle(.radioGroup)
        .accessibilityIdentifier(identifierPrefix)
    }

    private func swatches(for palette: ThemePalette) -> some View {
        let colors = palette.colors
        return HStack(spacing: 2) {
            ForEach([colors.canvas, colors.page, colors.paper], id: \.self) { color in
                Circle()
                    .fill(color)
                    .overlay(Circle().strokeBorder(.quaternary))
                    .frame(width: 14, height: 14)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview("Seletor de tema") {
    Form {
        Section("Aparência") {
            ThemePalettePicker(selection: .constant(.neutral))
        }
    }
    .formStyle(.grouped)
    .frame(width: 500)
}
