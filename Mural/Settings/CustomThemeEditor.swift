import SwiftUI

/// O editor do tema próprio: a roda de matiz e saturação, e três controles deslizantes (matiz, saturação e profundidade),
/// os dois primeiros equivalentes à roda para quem não usa o ponteiro. Aparece sob a grade de temas quando "Personalizado"
/// está escolhido, nos Ajustes e no popover da barra; a receita é uma só para o app (`ThemeStore.customRecipe`).
///
/// Enquanto a pessoa arrasta, só o editor se refaz: a amostra (`PaletteThumbnail`) é calculada do rascunho a cada
/// mudança. O app recebe a receita quando o ponteiro para (`ThemeStore.scheduleCustomRecipe`, espera reiniciada a cada
/// mudança) e a receita é gravada ao soltar; as capas dos murais só são refeitas depois de uma pausa maior ou ao fechar o
/// editor. Mudança sem ponteiro (setas na roda, VoiceOver, teclado nos controles) não tem "soltar": grava quando para.
struct CustomThemeEditor: View {
    let store: ThemeStore
    let identifierPrefix: String

    /// O que os controles mostram agora; o `ThemeStore` recebe depois da espera.
    @State private var draft: PaletteRecipe
    /// Verdadeiro enquanto um ponteiro está arrastando (a roda ou um controle deslizante).
    @State private var isAdjusting = false

    init(store: ThemeStore, identifierPrefix: String) {
        self.store = store
        self.identifierPrefix = identifierPrefix
        _draft = State(initialValue: store.customRecipe)
    }

    var body: some View {
        VStack(spacing: 10) {
            sample
            ThemeWheelView(
                hue: $draft.hue, saturation: $draft.saturation, identifier: "\(identifierPrefix)-custom-wheel",
                onEditingChanged: { adjusting($0) }
            )
            .frame(maxWidth: .infinity)

            CustomThemeSlider(
                title: "Matiz", value: $draft.hue, range: 0...359, step: 1,
                shownValue: "\(Int(draft.hue.rounded()))°", spokenValue: "\(Int(draft.hue.rounded())) graus",
                identifier: "\(identifierPrefix)-custom-hue", onEditingChanged: { adjusting($0) })
            CustomThemeSlider(
                title: "Saturação", value: $draft.saturation, range: PaletteRecipe.customSaturationRange, step: 0.01,
                shownValue: percent(draft.saturation), spokenValue: "\(Int((draft.saturation * 100).rounded())) por cento",
                identifier: "\(identifierPrefix)-custom-saturation", onEditingChanged: { adjusting($0) })
            CustomThemeSlider(
                title: "Profundidade", value: $draft.depth, range: PaletteRecipe.customDepthRange, step: 0.01,
                shownValue: percent(draft.depth), spokenValue: "\(Int((draft.depth * 100).rounded())) por cento",
                identifier: "\(identifierPrefix)-custom-depth", onEditingChanged: { adjusting($0) })
        }
        .onChange(of: draft) { store.scheduleCustomRecipe(draft, isAdjusting: isAdjusting) }
        .onDisappear {
            store.finishCustomRecipe(draft)
            store.flushCustomCoverMark()
        }
    }

    /// A amostra do rascunho, calculada aqui (10 tons) para a pessoa ver a cor sem o app inteiro refazer. Não fica
    /// escondida do VoiceOver: o rótulo leva os números do rascunho, que é como a mudança é percebida sem ver a cor.
    private var sample: some View {
        PaletteThumbnail(colors: ThemePalette.colors(from: draft.normalizedForCustomTheme.toneSet))
            .frame(width: 96)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Amostra do tema: matiz \(Int(draft.hue.rounded())) graus, saturação \(percent(draft.saturation)), profundidade \(percent(draft.depth))"
            )
            .accessibilityIdentifier("\(identifierPrefix)-custom-sample")
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// O ponteiro começou ou terminou um ajuste; ao terminar, a receita é gravada na hora.
    private func adjusting(_ isEditing: Bool) {
        isAdjusting = isEditing
        if !isEditing { store.finishCustomRecipe(draft) }
    }
}

/// Uma linha do editor: o nome, o controle deslizante e o valor.
private struct CustomThemeSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// O valor como aparece ao lado do controle ("35%").
    let shownValue: String
    /// O valor como o VoiceOver fala ("35 por cento"): o padrão do controle seria a posição na faixa, e não o número.
    let spokenValue: String
    let identifier: String
    let onEditingChanged: @MainActor (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 92, alignment: .leading)
            Slider(value: $value, in: range, step: step, onEditingChanged: { onEditingChanged($0) }) {
                Text(title)
            }
            .labelsHidden()
            .accessibilityValue(spokenValue)
            .accessibilityIdentifier(identifier)
            Text(shownValue)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}
