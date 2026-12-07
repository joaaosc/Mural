import Foundation
import SwiftUI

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

/// O tema próprio no seletor de tema: uma linha ("Personalizado", com a amostra do rascunho) que escolhe o tema e abre
/// ali mesmo o editor: a roda de matiz e saturação e três controles deslizantes (matiz, saturação e profundidade), cada um com
/// o seu campo numérico; os dois primeiros equivalem à roda para quem não usa o ponteiro. Vale nos Ajustes e no popover da
/// barra; a receita é uma só para o app (`ThemeStore.customRecipe`).
///
/// Enquanto a pessoa arrasta, só o editor se refaz: a amostra (`PaletteThumbnail`) é calculada do rascunho a cada
/// mudança. O app recebe a receita quando o ponteiro para (`ThemeStore.scheduleCustomRecipe`, espera reiniciada a cada
/// mudança) e a receita é gravada ao soltar; as capas dos murais só são refeitas depois de uma pausa maior ou ao fechar o
/// editor. Mudança sem ponteiro (setas na roda, VoiceOver, teclado nos controles) não tem "soltar": grava quando para.
struct CustomThemeEditor: View {
    let store: ThemeStore
    let identifierPrefix: String
    /// O tema próprio é o que está em uso: a amostra da linha ganha a marca das amostras da grade.
    let isSelected: Bool
    /// A altura da amostra da linha, a mesma das amostras da grade.
    let thumbnailHeight: CGFloat
    /// O editor está à vista. Fechado, sobra só a linha: os controles só aparecem quando interessam.
    @Binding var isExpanded: Bool
    /// O foco do teclado das amostras do seletor, para a linha entrar na mesma ordem delas.
    let focus: FocusState<ThemePalette?>.Binding
    /// Escolhe o tema próprio.
    let select: () -> Void

    /// O que os controles mostram agora; o `ThemeStore` recebe depois da espera.
    @State private var draft: PaletteRecipe
    /// Verdadeiro enquanto um ponteiro está arrastando (a roda ou um controle deslizante).
    @State private var isAdjusting = false
    @State private var tracker = CustomThemeDraftTracker()
    /// As cores da amostra, refeitas só quando a receita ajustada muda (10 tons e cores dinâmicas custam).
    @State private var sampleColors: ThemePalette.Colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        store: ThemeStore, identifierPrefix: String, isSelected: Bool, thumbnailHeight: CGFloat, isExpanded: Binding<Bool>,
        focus: FocusState<ThemePalette?>.Binding, select: @escaping () -> Void
    ) {
        self.store = store
        self.identifierPrefix = identifierPrefix
        self.isSelected = isSelected
        self.thumbnailHeight = thumbnailHeight
        _isExpanded = isExpanded
        self.focus = focus
        self.select = select
        _draft = State(initialValue: store.customRecipe)
        _sampleColors = State(initialValue: ThemePalette.colors(from: store.customRecipe.normalizedForCustomTheme.toneSet))
    }

    var body: some View {
        // Um triângulo de revelar na borda de entrada, a linha e, aberto, o editor encostado nela. Montado à mão, e não com o
        // `DisclosureGroup` do sistema, para o triângulo e a linha serem dois botões comuns, cada um uma parada do Tab: só com
        // o teclado dá para abrir o editor e para escolher o tema próprio (há teste de interface disso).
        VStack(alignment: .leading) {
            HStack {
                disclosure
                row
            }
            if isExpanded {
                controls
                    .transition(.opacity)
            }
        }
        // Abrir e fechar mudam a altura do popover: a troca é animada, para não parecer outro popover no lugar.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isExpanded)
        .onChange(of: draft) {
            if tracker.draftChanged(draft) { store.scheduleCustomRecipe(draft, isAdjusting: isAdjusting) }
        }
        .onChange(of: draft.normalizedForCustomTheme) {
            sampleColors = ThemePalette.colors(from: draft.normalizedForCustomTheme.toneSet)
        }
        .onChange(of: store.customRecipe) {
            if let next = tracker.storeChanged(to: store.customRecipe, draft: draft) { draft = next }
        }
    }

    /// A linha do tema próprio: a amostra do rascunho e o nome, num botão só, que escolhe o tema e abre o editor. A amostra é
    /// desenhada por cima, fora do botão (que só guarda o lugar dela), para seguir um elemento próprio do VoiceOver.
    private var row: some View {
        Button {
            select()
            isExpanded = true
        } label: {
            HStack {
                Color.clear.frame(width: thumbnailWidth, height: thumbnailHeight)
                Text("Personalizado")
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focused(focus, equals: .custom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tema Personalizado")
        .accessibilityAddTraits(.isButton)
        // O elemento único (`children: .ignore`) não herda a ação do botão: sem esta, o VoiceOver não escolhe o tema.
        .accessibilityAction {
            select()
            isExpanded = true
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix)-custom")
        .overlay(alignment: .leading) { sample }
    }

    /// O triângulo de revelar: aponta para dentro com o editor fechado e para baixo com ele aberto, como os do sistema, e
    /// abre ou fecha o editor sem mudar o tema em uso.
    private var disclosure: some View {
        Button {
            isExpanded.toggle()
        } label: {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                // A área de clique no tamanho mínimo de um controle do macOS, e não só a do desenho.
                .frame(width: 20, height: thumbnailHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isExpanded
                ? String(localized: "Fechar o editor do tema personalizado")
                : String(localized: "Abrir o editor do tema personalizado")
        )
        .accessibilityIdentifier("\(identifierPrefix)-custom-disclosure")
    }

    /// A largura da amostra da linha, na proporção das amostras da grade.
    private var thumbnailWidth: CGFloat { (thumbnailHeight * 1.4).rounded() }

    /// A amostra do rascunho, com cores calculadas aqui (`sampleColors`) para a pessoa ver a cor sem o app inteiro refazer. Não fica
    /// escondida do VoiceOver: o rótulo leva os números do rascunho, que é como a mudança é percebida sem ver a cor.
    private var sample: some View {
        PaletteThumbnail(colors: sampleColors, isSelected: isSelected, height: thumbnailHeight)
            .frame(width: thumbnailWidth)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text(
                    """
                    Amostra do tema: matiz \(Int(draft.hue.rounded())) graus, saturação \(percent(draft.saturation)), \
                    profundidade \(percent(draft.depth))
                    """,
                    comment: "Descrição falada da amostra do tema; matiz, saturação e profundidade são valores do rascunho."
                )
            )
            // Sem papel o elemento único sai como "desconhecido"; é uma imagem do tema.
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("\(identifierPrefix)-custom-sample")
    }

    /// A roda, os três controles com os seus campos e "Restaurar".
    private var controls: some View {
        VStack {
            ThemeWheelView(
                hue: $draft.hue, saturation: $draft.saturation, identifier: "\(identifierPrefix)-custom-wheel",
                onEditingChanged: { adjusting($0) }
            )
            .frame(maxWidth: .infinity)

            // Em grade, para os rótulos terminarem na mesma coluna e os controles e os campos começarem alinhados.
            Grid(alignment: .leading) {
                sliderRow(
                    String(localized: "Matiz", comment: "Nome do controle de matiz do tema."), value: $draft.hue,
                    range: 0...359, step: 1, scale: 1, unit: "°",
                    fieldTitle: String(localized: "Matiz em graus", comment: "Rótulo acessível do campo de matiz."),
                    spokenValue: String(
                        localized: "\(Int(draft.hue.rounded())) graus",
                        comment: "Valor falado do matiz do tema, em graus."
                    ), identifier: "custom-hue")
                sliderRow(
                    String(localized: "Saturação", comment: "Nome do controle de saturação do tema."), value: $draft.saturation,
                    range: PaletteRecipe.customSaturationRange, step: 0.01, scale: 100,
                    unit: "%",
                    fieldTitle: String(
                        localized: "Saturação em por cento", comment: "Rótulo acessível do campo de saturação."
                    ),
                    spokenValue: String(
                        localized: "\(Int((draft.saturation * 100).rounded())) por cento",
                        comment: "Valor falado da saturação do tema, em porcentagem."
                    ), identifier: "custom-saturation")
                sliderRow(
                    String(localized: "Profundidade", comment: "Nome do controle de profundidade do tema."), value: $draft.depth,
                    range: PaletteRecipe.customDepthRange, step: 0.01, scale: 100,
                    unit: "%",
                    fieldTitle: String(
                        localized: "Profundidade em por cento", comment: "Rótulo acessível do campo de profundidade."
                    ),
                    spokenValue: String(
                        localized: "\(Int((draft.depth * 100).rounded())) por cento",
                        comment: "Valor falado da profundidade do tema, em porcentagem."
                    ), identifier: "custom-depth")
            }

            Button("Restaurar") { draft = .customDefault }
                .disabled(draft.normalizedForCustomTheme == .customDefault)
                .help("Volta o tema personalizado à cor de partida")
                .accessibilityHint("Volta o tema personalizado à cor de partida")
                .accessibilityIdentifier("\(identifierPrefix)-custom-reset")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.top, 4)
        // Fechar o editor (ou o popover, ou os Ajustes) entrega o que ainda estava a caminho.
        .onDisappear {
            if tracker.shouldCommitOnClose(isAdjusting: isAdjusting) { store.finishCustomRecipe(draft) }
            store.flushCustomCoverMark()
        }
    }

    /// Uma linha do editor: o nome, o controle deslizante e o campo com o valor exato.
    private func sliderRow(
        _ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, scale: Double, unit: String,
        fieldTitle: String, spokenValue: String, identifier: String
    ) -> some View {
        GridRow {
            // O rótulo que apresenta o controle termina em dois-pontos; para o VoiceOver o nome já está no controle.
            Text("\(title):", comment: "Nome do controle deslizante do tema, seguido de dois-pontos.")
                .gridColumnAlignment(.trailing)
                .accessibilityHidden(true)
            Slider(value: stepped(value, by: step), in: range, onEditingChanged: { adjusting($0) }) {
                Text(title)
            }
            .labelsHidden()
            // O padrão do controle seria falar a posição na faixa, e não o número ("35 por cento").
            .accessibilityValue(spokenValue)
            .accessibilityIdentifier("\(identifierPrefix)-\(identifier)")
            CustomThemeValueField(
                title: fieldTitle, value: value, range: range, scale: scale, unit: unit,
                identifier: "\(identifierPrefix)-\(identifier)-field")
        }
    }

    /// O valor do controle preso ao passo (graus ou centésimos inteiros). O controle não recebe o passo de propósito: com
    /// ele o sistema desenha uma marca por passo, e 360 marcas viravam uma barra escura sob a trilha.
    private func stepped(_ value: Binding<Double>, by step: Double) -> Binding<Double> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step })
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    /// O ponteiro começou ou terminou um ajuste; ao terminar, a receita é gravada na hora. Vale também quando o app já
    /// mostrou o rascunho numa pausa do arrasto (mostrar não grava); num editor parado o rascunho é a receita do app, e
    /// gravá-la de novo não muda nada.
    private func adjusting(_ isEditing: Bool) {
        isAdjusting = isEditing
        if !isEditing { store.finishCustomRecipe(draft) }
    }
}
