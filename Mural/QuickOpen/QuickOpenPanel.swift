import SwiftUI

/// O painel do Abrir Rápido: flutua no centro-alto da janela, com um campo e a lista logo abaixo. Vive como `overlay` da janela
/// principal e só desenha algo enquanto `model.isPresented`; enquanto aberto, um clique fora ou Esc o fecha.
///
/// É camada de controles: um vidro `regular` só, atrás de tudo. As linhas e a seleção usam preenchimento (nada de vidro sobre
/// vidro), e o texto fica por cima do vidro, não dentro dele, para a acessibilidade enxergar cada linha.
struct QuickOpenPanel: View {
    let model: QuickOpenModel

    static let width: CGFloat = 560
    static let rowHeight: CGFloat = 40
    static let maximumVisibleRows = 8
    private static let cornerRadius: CGFloat = 20
    private static let listInset: CGFloat = 8

    /// O foco mora aqui, na mesma view do `TextField`.
    @FocusState private var isFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack(alignment: .top) {
            if model.isPresented {
                // Cobre a janela: um clique fora do painel o fecha. Fica fora da árvore de acessibilidade (o Esc é o caminho).
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { model.dismiss() }
                    .accessibilityHidden(true)
                panel
                    .padding(.top, 72)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: model.isPresented)
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)
        return VStack(spacing: 0) {
            field
            Divider()
            results
        }
        .frame(width: Self.width)
        .containerShape(shape)
        // Um vidro só, por baixo do conteúdo. Com "Reduzir transparência", fundo sólido e contorno no lugar dele.
        .background { Color.clear.glassEffect(reduceTransparency ? .identity : .regular, in: shape) }
        .background(reduceTransparency ? AnyShapeStyle(.background) : AnyShapeStyle(.clear), in: shape)
        .overlay { shape.strokeBorder(.separator, lineWidth: reduceTransparency ? 1 : 0) }
        .screenSheen(in: shape)
        .clipShape(shape)
        .shadow(color: .black.opacity(reduceTransparency ? 0.2 : 0), radius: 16, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Abrir Rápido")
        .accessibilityIdentifier("quick-open-panel")
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Abrir mural, cartão ou comando", text: Bindable(model).query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isFieldFocused)
                .onSubmit { model.activateSelected() }
                .onKeyPress(.upArrow) {
                    model.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    model.moveSelection(by: 1)
                    return .handled
                }
                .onExitCommand { model.dismiss() }
                .accessibilityIdentifier("quick-open-field")
                // Atende o pedido de teclado a cada abertura. Com o painel ainda entrando (animação), o primeiro pedido pode não
                // pegar e o teclado cairia em outro lugar: pede de novo depois que ele assenta.
                .task(id: model.focusRequest) {
                    isFieldFocused = true
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    if !isFieldFocused { isFieldFocused = true }
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var results: some View {
        if model.rows.isEmpty {
            Text("Nenhum resultado")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: Self.rowHeight + 2 * Self.listInset)
                .accessibilityIdentifier("quick-open-empty")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { position, row in
                            QuickOpenRow(row: row, position: position, isSelected: position == model.selection) {
                                model.activate(at: position)
                            }
                            .id(row.id)
                        }
                    }
                    .padding(Self.listInset)
                }
                .scrollIndicators(.automatic)
                .frame(height: CGFloat(min(model.rows.count, Self.maximumVisibleRows)) * Self.rowHeight + 2 * Self.listInset)
                .onChange(of: model.selection) { _, selection in
                    guard model.rows.indices.contains(selection) else { return }
                    proxy.scrollTo(model.rows[selection].id)
                }
            }
        }
    }
}
