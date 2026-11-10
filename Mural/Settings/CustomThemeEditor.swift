import SwiftUI

/// O editor do tema próprio: a roda de matiz e saturação, e três controles deslizantes (matiz, saturação e profundidade),
/// os dois primeiros equivalentes à roda para quem não usa o ponteiro. Aparece sob a grade de temas quando "Personalizado"
/// está escolhido, nos Ajustes e no popover da barra; a receita é uma só para o app (`ThemeStore.customRecipe`).
///
/// A prévia é o próprio app: enquanto a pessoa arrasta, a receita vai ao `ThemeStore` no máximo uma vez a cada
/// `previewInterval` (para as telas inteiras não refazerem a cada quadro, sem esperar o ponteiro parar) e só é gravada
/// ao soltar. Mudança sem ponteiro (setas na roda, VoiceOver, teclado nos controles) não tem "soltar": a gravação sai na
/// mesma passada da prévia.
struct CustomThemeEditor: View {
    let store: ThemeStore
    let identifierPrefix: String

    /// O que os controles mostram agora; o `ThemeStore` recebe depois da espera.
    @State private var draft: PaletteRecipe
    /// Verdadeiro enquanto um ponteiro está arrastando (a roda ou um controle deslizante).
    @State private var isAdjusting = false
    /// A passada da prévia que está esperando a vez; mudanças que chegam enquanto ela espera entram nela.
    @State private var pendingPreview: Task<Void, Never>?

    private static let previewInterval: Duration = .milliseconds(80)

    init(store: ThemeStore, identifierPrefix: String) {
        self.store = store
        self.identifierPrefix = identifierPrefix
        _draft = State(initialValue: store.customRecipe)
    }

    var body: some View {
        VStack(spacing: 10) {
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
        .onChange(of: draft) { schedulePreview() }
        .onDisappear {
            pendingPreview?.cancel()
            pendingPreview = nil
            finish()
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// O ponteiro começou ou terminou um ajuste; ao terminar, a receita é gravada na hora.
    private func adjusting(_ isEditing: Bool) {
        isAdjusting = isEditing
        if !isEditing { finish() }
    }

    /// Marca uma passada da prévia para daqui a `previewInterval`, se não houver uma esperando. Ela lê a receita só no fim
    /// da espera, então a última mudança sempre chega ao app.
    private func schedulePreview() {
        guard pendingPreview == nil else { return }
        pendingPreview = Task {
            try? await Task.sleep(for: Self.previewInterval)
            guard !Task.isCancelled else { return }
            pendingPreview = nil
            store.previewCustomRecipe(draft)
            if !isAdjusting { commitIfChanged() }
        }
    }

    /// Mostra e grava o que os controles têm agora (ao soltar, ou ao fechar o editor no meio de um ajuste).
    private func finish() {
        store.previewCustomRecipe(draft)
        commitIfChanged()
    }

    /// Grava só se a receita difere da gravada: abrir o editor sem mexer não escreve nas preferências. A marca da capa
    /// identifica a receita ajustada (uma receita, uma marca), então comparar as marcas compara as receitas.
    private func commitIfChanged() {
        let recipe = draft.normalizedForCustomTheme
        if recipe.coverMark != store.customCoverMark { store.commitCustomRecipe(recipe) }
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
