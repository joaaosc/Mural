import AppKit
import SwiftUI

/// O seletor de paleta: uma grade de amostras, cada uma com o mural, a página e o papel da paleta e o nome embaixo. Serve
/// aos Ajustes (paleta padrão) e ao popover da barra (tema do mural da frente); cada um passa a sua seleção e o prefixo dos
/// identificadores de acessibilidade. A última amostra, "Personalizado…", escolhe o tema próprio e abre sob a grade o
/// editor dele (`CustomThemeEditor`).
struct ThemePalettePicker: View {
    /// `nil` deixa nenhuma opção marcada: o popover do mural usa isso quando ele segue o padrão, e assim tocar na paleta
    /// que é igual ao padrão também muda a seleção (e fixa o mural nela).
    @Binding var selection: ThemePalette?
    var identifierPrefix = "settings-theme"
    /// A amostra com o foco do teclado. Com o Teclado Completo ligado, o sistema punha o foco na primeira amostra ao abrir,
    /// e o anel dela parecia uma segunda seleção ("Neutro" sempre marcada): o foco agora nasce na paleta que vale.
    @FocusState private var focusedPalette: ThemePalette?

    init(selection: Binding<ThemePalette>, identifierPrefix: String = "settings-theme") {
        _selection = Binding(
            get: { selection.wrappedValue },
            set: { if let value = $0 { selection.wrappedValue = value } })
        self.identifierPrefix = identifierPrefix
    }

    init(optionalSelection: Binding<ThemePalette?>, identifierPrefix: String = "settings-theme") {
        _selection = optionalSelection
        self.identifierPrefix = identifierPrefix
    }

    /// As colunas se ajustam à largura: quatro no popover (largura ideal de 340), cinco ou seis nos Ajustes.
    private static let columns = [GridItem(.adaptive(minimum: 72, maximum: 96), spacing: 10, alignment: .top)]

    var body: some View {
        // A grade nunca rola: nos Ajustes o formulário já rola, e o popover se ajusta ao conteúdo (o `ThemePopover`
        // não limita a altura), então um `ScrollView` de reserva nunca seria escolhido. Com 15 amostras em quatro colunas
        // são quatro fileiras, e o editor do tema próprio soma uma roda e três linhas, ainda abaixo de qualquer tela.
        VStack(alignment: .leading, spacing: 16) {
            grid
            if selection == .custom {
                CustomThemeEditor(store: ThemeStore.shared, identifierPrefix: identifierPrefix)
            }
        }
        // Sem largura proposta (o popover se ajusta ao conteúdo), a grade pede a de quatro colunas.
        .frame(idealWidth: 340)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tema")
        .accessibilityIdentifier(identifierPrefix)
    }

    private var grid: some View {
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 12) {
            ForEach(ThemePalette.allCases) { palette in
                PaletteSwatchButton(palette: palette, isSelected: selection == palette) {
                    // Antes de trocar: a onda da troca parte do ponteiro e precisa saber a paleta de agora (`ThemeSpread`).
                    ThemeSpread.shared.request(from: NSEvent.mouseLocation, previous: ThemeStore.shared.palette)
                    selection = palette
                }
                .focused($focusedPalette, equals: palette)
                .accessibilityIdentifier("\(identifierPrefix)-\(palette.rawValue)")
            }
        }
        // Sem tema próprio (o mural segue o padrão), o foco vai para a paleta padrão, que é a que está valendo.
        .defaultFocus($focusedPalette, selection ?? ThemeStore.shared.defaultPalette)
    }
}

/// Uma amostra: miniatura da paleta (página à esquerda, mural com um cartão de papel) e o nome. A escolhida ganha borda e
/// marca na cor de destaque; para o VoiceOver, é um botão com o nome da paleta e o traço "selecionado".
private struct PaletteSwatchButton: View {
    let palette: ThemePalette
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                thumbnail
                Text(palette == .custom ? "Personalizado…" : palette.title)
                    .font(.caption)
                    // Texto principal em todas: o secundário ficaria abaixo de 4,5:1 sobre o fundo do popover, e a
                    // escolhida já se distingue pela borda e pela marca.
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    // "Personalizado…" é o nome mais comprido e, na coluna mais estreita, cortaria as reticências.
                    .minimumScaleFactor(0.8)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(palette.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var thumbnail: some View {
        PaletteThumbnail(colors: palette.colors, isSelected: isSelected)
    }
}

/// O desenho da amostra (página, mural e papel), a partir das cores; o editor do tema próprio o usa para mostrar o
/// rascunho ao vivo sem passar pelo `ThemeStore`.
struct PaletteThumbnail: View {
    let colors: ThemePalette.Colors
    var isSelected = false

    private static let corner: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        return HStack(spacing: 0) {
            colors.page.frame(width: 18)
            LinearGradient(colors: [colors.canvas, colors.canvasDeep], startPoint: .top, endPoint: .bottom)
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(colors.paper)
                        .frame(width: 30, height: 22)
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                }
        }
        .frame(height: 50)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2.5 : 1)
        }
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .tint)
                    .font(.system(size: 14))
                    .padding(4)
            }
        }
    }
}

#Preview("Seletor de tema nos Ajustes") {
    @Previewable @State var selection = ThemePalette.warm
    Form {
        Section("Aparência") {
            ThemePalettePicker(selection: $selection)
        }
    }
    .formStyle(.grouped)
    .frame(width: 500)
}

#Preview("Seletor de tema no popover") {
    @Previewable @State var selection: ThemePalette? = nil
    VStack(alignment: .leading, spacing: 12) {
        ThemePalettePicker(optionalSelection: $selection, identifierPrefix: "theme")
        Divider()
        Button("Usar o padrão do app") { selection = nil }
    }
    .padding(16)
    .frame(minWidth: 220)
    .fixedSize()
}
