import SwiftUI

/// O editor do tema próprio: a roda de matiz e saturação, e três controles deslizantes (matiz, saturação e profundidade),
/// os dois primeiros equivalentes à roda para quem não usa o ponteiro. Aparece sob a grade de temas quando "Personalizado"
/// está escolhido, nos Ajustes e no popover da barra; a receita é uma só para o app (`ThemeStore.customRecipe`).
///
/// Enquanto a pessoa arrasta, só o editor se refaz: a amostra (`PaletteThumbnail`) é calculada do rascunho a cada
/// mudança. O app recebe a receita quando o ponteiro para (`ThemeStore.scheduleCustomRecipe`, espera reiniciada a cada
/// mudança) e a receita é gravada ao soltar; as capas dos murais só são refeitas depois de uma pausa maior ou ao fechar o
/// editor. Mudança sem ponteiro (setas na roda, VoiceOver, teclado nos controles) não tem "soltar": grava quando para.
/// A regra de sincronia entre o rascunho de um editor e o `ThemeStore`, que pode estar sendo mexido por outro editor
/// (Ajustes e popover da barra abertos juntos). Fica fora da view para ser testada: só quem mexeu grava ao fechar, e um
/// editor parado acompanha a receita nova do app sem que isso volte para o app.
struct CustomThemeDraftTracker: Equatable {
    /// Receita que o editor acabou de adotar do app; a mudança de rascunho que ela causa não é do usuário.
    private var adopted: PaletteRecipe?
    /// Verdadeiro enquanto o rascunho tem uma mudança da pessoa que o app ainda não recebeu.
    private(set) var hasEdited = false

    /// O rascunho mudou; devolve se a mudança é da pessoa e deve ser agendada no app.
    mutating func draftChanged(_ draft: PaletteRecipe) -> Bool {
        if draft == adopted {
            adopted = nil
            return false
        }
        hasEdited = true
        return true
    }

    /// O app mudou a receita (outro editor); devolve o rascunho novo se este editor, parado, deve acompanhá-la.
    mutating func storeChanged(to recipe: PaletteRecipe, draft: PaletteRecipe) -> PaletteRecipe? {
        // O app chegou ao rascunho deste editor: a entrega terminou e ele volta a ser um editor parado. Sem isso, quem mexeu
        // uma vez nunca mais acompanhava o outro editor e, ao fechar, regravava o rascunho velho por cima da receita nova.
        if recipe == draft.normalizedForCustomTheme {
            hasEdited = false
            return nil
        }
        guard !hasEdited else { return nil }
        adopted = recipe
        return recipe
    }

    /// Ao fechar: o editor que ninguém mexeu não regrava a receita velha dele por cima da nova.
    func shouldCommitOnClose(isAdjusting: Bool) -> Bool { hasEdited || isAdjusting }
}

struct CustomThemeEditor: View {
    let store: ThemeStore
    let identifierPrefix: String

    /// O que os controles mostram agora; o `ThemeStore` recebe depois da espera.
    @State private var draft: PaletteRecipe
    /// Verdadeiro enquanto um ponteiro está arrastando (a roda ou um controle deslizante).
    @State private var isAdjusting = false
    @State private var tracker = CustomThemeDraftTracker()
    /// As cores da amostra, refeitas só quando a receita ajustada muda (10 tons e cores dinâmicas custam).
    @State private var sampleColors: ThemePalette.Colors

    init(store: ThemeStore, identifierPrefix: String) {
        self.store = store
        self.identifierPrefix = identifierPrefix
        _draft = State(initialValue: store.customRecipe)
        _sampleColors = State(initialValue: ThemePalette.colors(from: store.customRecipe.normalizedForCustomTheme.toneSet))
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
        .onChange(of: draft) {
            if tracker.draftChanged(draft) { store.scheduleCustomRecipe(draft, isAdjusting: isAdjusting) }
        }
        .onChange(of: draft.normalizedForCustomTheme) {
            sampleColors = ThemePalette.colors(from: draft.normalizedForCustomTheme.toneSet)
        }
        .onChange(of: store.customRecipe) {
            if let next = tracker.storeChanged(to: store.customRecipe, draft: draft) { draft = next }
        }
        .onDisappear {
            if tracker.shouldCommitOnClose(isAdjusting: isAdjusting) { store.finishCustomRecipe(draft) }
            store.flushCustomCoverMark()
        }
    }

    /// A amostra do rascunho, com cores calculadas aqui (`sampleColors`) para a pessoa ver a cor sem o app inteiro refazer. Não fica
    /// escondida do VoiceOver: o rótulo leva os números do rascunho, que é como a mudança é percebida sem ver a cor.
    private var sample: some View {
        PaletteThumbnail(colors: sampleColors)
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

    /// O ponteiro começou ou terminou um ajuste; ao terminar, a receita é gravada na hora. Vale também quando o app já
    /// mostrou o rascunho numa pausa do arrasto (mostrar não grava); num editor parado o rascunho é a receita do app, e
    /// gravá-la de novo não muda nada.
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
