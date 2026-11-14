import AppKit
import SwiftUI

/// O seletor de paleta: uma grade com os temas prontos, cada um com o mural, a página e o papel da paleta e o nome embaixo,
/// e, logo abaixo, a linha do tema próprio, que escolhe "Personalizado" e abre ali o editor dele (`CustomThemeEditor`).
/// Serve aos Ajustes (paleta padrão) e ao popover da barra (tema do mural da frente); cada um passa a sua seleção e o
/// prefixo dos identificadores de acessibilidade.
struct ThemePalettePicker: View {
    /// `nil` deixa nenhuma opção marcada: o popover do mural usa isso quando ele segue o padrão, e assim tocar na paleta
    /// que é igual ao padrão também muda a seleção (e fixa o mural nela).
    @Binding var selection: ThemePalette?
    var identifierPrefix = "settings-theme"
    /// No popover da barra as amostras são menores, para as 14 caberem em três fileiras e o popover ficar baixo.
    var isCompact = false
    /// O foco das amostras quando quem usa o seletor precisa decidir o foco inicial de uma área maior (o popover).
    private var outerFocus: FocusState<ThemePalette?>.Binding?
    /// A amostra com o foco do teclado. Com o Teclado Completo ligado, o sistema punha o foco na primeira amostra ao abrir,
    /// e o anel dela parecia uma segunda seleção ("Neutro" sempre marcada): o foco agora nasce na paleta que vale.
    @FocusState private var ownFocus: ThemePalette?
    /// O editor do tema próprio está à vista: aberto quando o tema em uso é o próprio, fechado nos demais.
    @State private var isCustomExpanded: Bool

    init(selection: Binding<ThemePalette>, identifierPrefix: String = "settings-theme") {
        _selection = Binding(
            get: { selection.wrappedValue },
            set: { if let value = $0 { selection.wrappedValue = value } })
        self.identifierPrefix = identifierPrefix
        _isCustomExpanded = State(initialValue: selection.wrappedValue == .custom)
    }

    init(
        optionalSelection: Binding<ThemePalette?>, identifierPrefix: String = "settings-theme", isCompact: Bool = false,
        focus: FocusState<ThemePalette?>.Binding? = nil
    ) {
        _selection = optionalSelection
        self.identifierPrefix = identifierPrefix
        self.isCompact = isCompact
        outerFocus = focus
        _isCustomExpanded = State(initialValue: optionalSelection.wrappedValue == .custom)
    }

    /// Os temas prontos, na ordem da grade; o próprio tem a linha dele.
    private static let presets = ThemePalette.allCases.filter { $0 != .custom }

    private var focus: FocusState<ThemePalette?>.Binding { outerFocus ?? $ownFocus }
    private var thumbnailHeight: CGFloat { isCompact ? 42 : 50 }

    /// Nos Ajustes as colunas se ajustam à largura (cinco ou seis).
    private static let columns = [GridItem(.adaptive(minimum: 72, maximum: 96), spacing: 10, alignment: .top)]
    private static let compactColumns = 5
    private static let compactRows = stride(from: 0, to: presets.count, by: compactColumns).map {
        Array(presets[$0..<min($0 + compactColumns, presets.count)])
    }

    var body: some View {
        // A grade não rola: nos Ajustes o formulário já rola, e o popover (`ThemePopover`) é quem limita a altura e rola.
        VStack(alignment: .leading, spacing: 12) {
            grid
            CustomThemeEditor(
                store: ThemeStore.shared, identifierPrefix: identifierPrefix, isSelected: selection == .custom,
                thumbnailHeight: thumbnailHeight, isExpanded: $isCustomExpanded, focus: focus
            ) {
                selection = .custom
            }
        }
        // Sem tema próprio (o mural segue o padrão), o foco vai para a paleta padrão, que é a que está valendo.
        .defaultFocus(focus, selection ?? ThemeStore.shared.defaultPalette)
        // Escolher outro tema fecha o editor do próprio; escolher o próprio (por qualquer caminho) o abre. O foco do teclado
        // acompanha a escolha feita com o ponteiro: parado na amostra anterior, o anel dele parecia uma segunda seleção.
        .onChange(of: selection) {
            isCustomExpanded = selection == .custom
            if let selection { focus.wrappedValue = selection }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tema")
        .accessibilityIdentifier(identifierPrefix)
    }

    /// No popover a grade fica dentro de um `ScrollView`, e ali a grade preguiçosa só pede a altura da primeira fileira
    /// (o popover abria com duas à vista): as fileiras são montadas inteiras, cinco colunas de mesma largura.
    @ViewBuilder private var grid: some View {
        if isCompact {
            VStack(spacing: 12) {
                ForEach(Self.compactRows, id: \.self) { row in
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(row) { swatch($0) }
                        // A última fileira é mais curta: lugares vazios mantêm a largura das colunas.
                        ForEach(row.count..<Self.compactColumns, id: \.self) { _ in Color.clear.frame(height: 0) }
                    }
                }
            }
        } else {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 12) {
                ForEach(Self.presets) { swatch($0) }
            }
        }
    }

    private func swatch(_ palette: ThemePalette) -> some View {
        PaletteSwatchButton(palette: palette, isSelected: selection == palette, thumbnailHeight: thumbnailHeight) {
            selection = palette
        }
        .focused(focus, equals: palette)
        .accessibilityIdentifier("\(identifierPrefix)-\(palette.rawValue)")
    }
}

/// Uma amostra: miniatura da paleta (página à esquerda, mural com um cartão de papel) e o nome. A escolhida ganha borda e
/// marca na cor de destaque; para o VoiceOver, é um botão "Tema" com o nome da paleta e o traço "selecionado".
private struct PaletteSwatchButton: View {
    let palette: ThemePalette
    let isSelected: Bool
    let thumbnailHeight: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                PaletteThumbnail(colors: palette.colors, isSelected: isSelected, height: thumbnailHeight)
                // No tamanho dos rótulos sob miniaturas do sistema e sem encolher: o nome mais comprido da grade
                // ("Terracota") cabe inteiro na coluna mais estreita.
                Text(palette.title)
                    .font(.subheadline)
                    // Texto principal em todas: o secundário ficaria abaixo de 4,5:1 sobre o fundo do popover, e a
                    // escolhida já se distingue pela borda e pela marca.
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        // Só o nome ("Quente") não dizia o que o botão escolhe.
        .accessibilityLabel("Tema \(palette.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// O desenho da amostra (página, mural e papel), a partir das cores; o editor do tema próprio o usa para mostrar o
/// rascunho ao vivo sem passar pelo `ThemeStore`.
struct PaletteThumbnail: View {
    let colors: ThemePalette.Colors
    var isSelected = false
    /// 50 nos Ajustes; menor no popover da barra. A página e o papel encolhem na mesma proporção.
    var height: CGFloat = 50

    private static let corner: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        let scale = height / 50
        return HStack(spacing: 0) {
            colors.page.frame(width: 18 * scale)
            LinearGradient(colors: [colors.canvas, colors.canvasDeep], startPoint: .top, endPoint: .bottom)
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(colors.paper)
                        .frame(width: 30 * scale, height: 22 * scale)
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                }
        }
        .frame(height: height)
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
    ThemePalettePicker(optionalSelection: $selection, identifierPrefix: "theme", isCompact: true)
        .padding()
        .frame(width: 360)
}
