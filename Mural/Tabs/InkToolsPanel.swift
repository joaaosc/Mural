import MuralKit
import SwiftUI

/// Quando o painel de desenho aparece no rodapé da barra lateral.
enum InkToolsPanelVisibility {
    /// A altura mínima, em pontos, do topo da janela até a linha "N murais" para o painel aparecer. Aberto, o painel ocupa uns
    /// 230 pt (título, ferramentas, espessura, três linhas de cores e "Limpar Desenhos…"); com 520 pt sobram perto de 250 pt
    /// para a busca e a lista de murais, umas quatro linhas. Abaixo disso a lista vale mais que o painel, e o menu Desenhar
    /// continua com tudo.
    static let minimumSidebarHeight: CGFloat = 520

    /// O painel aparece com um mural aberto na aba ativa, sem a galeria na frente e com a barra alta o bastante.
    ///
    /// Dentro de uma pasta, na página de um cartão ou num mural só para ver ele continua na tela, desabilitado: a barra lateral
    /// não muda de tamanho a cada entrada numa pasta.
    static func shows(hasSelectedTab: Bool, showsGallery: Bool, sidebarHeight: CGFloat) -> Bool {
        hasSelectedTab && !showsGallery && sidebarHeight >= minimumSidebarHeight
    }
}

/// A escolha do seletor de ferramenta: nenhuma, uma das três de desenho ou o apagador.
enum InkPanelTool: Hashable, CaseIterable, Identifiable {
    case none
    case pen
    case marker
    case highlighter
    case eraser

    var id: Self { self }

    init(mode: InkToolbox.Mode?) {
        switch mode {
        case nil: self = .none
        case .erase: self = .eraser
        case .draw(.pen): self = .pen
        case .draw(.marker): self = .marker
        case .draw(.highlighter): self = .highlighter
        }
    }

    /// A ferramenta de desenho deste item; `nil` para nenhuma e para o apagador.
    var inkTool: InkTool? {
        switch self {
        case .pen: .pen
        case .marker: .marker
        case .highlighter: .highlighter
        case .none, .eraser: nil
        }
    }

    var title: String {
        switch self {
        case .none: "Nenhuma Ferramenta"
        case .eraser: "Apagador"
        case .pen, .marker, .highlighter: inkTool?.menuTitle ?? ""
        }
    }

    /// A dica com a tecla do menu Desenhar: "Lápis (P)".
    var help: String {
        switch self {
        case .none: "\(title) (Esc)"
        case .eraser: "\(title) (E)"
        case .pen, .marker, .highlighter: "\(title) (\(String(inkTool?.shortcutKey ?? " ").uppercased()))"
        }
    }

    var systemImage: String {
        switch self {
        case .none: "pointer.arrow"
        case .pen: "pencil.tip"
        case .marker: "paintbrush.pointed"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .none: "ink-tool-none"
        case .pen: "ink-tool-pen"
        case .marker: "ink-tool-marker"
        case .highlighter: "ink-tool-highlighter"
        case .eraser: "ink-tool-eraser"
        }
    }
}

extension InkColor {
    /// O identificador da bolinha da cor no painel: `ink-color-007aff`.
    var panelIdentifier: String {
        "ink-color-" + displayHex.dropFirst().lowercased()
    }
}

/// A galeria de murais na frente da aba ativa. Quando `MuralTabs` tem a galeria, a propriedade dele vale (um membro do próprio
/// tipo tem precedência sobre o padrão do protocolo); sem ela, vale o padrão: a galeria nunca está na frente.
protocol GalleryPresenting {
    var showsGallery: Bool { get }
}

extension GalleryPresenting {
    var showsGallery: Bool { false }
}

extension MuralTabs: GalleryPresenting {}

/// O painel de desenho no rodapé da barra lateral: o mesmo que o menu Desenhar, à mão. A ferramenta, a cor e a espessura são
/// as da `InkToolbox` da aba ativa; o painel não guarda nada além de estar recolhido ou não.
///
/// Some sem mural aberto, com a galeria na frente e em janela baixa (`InkToolsPanelVisibility`).
struct InkToolsPanel: View {
    let tabs: MuralTabs

    /// Do topo da janela até a base do painel (a linha "N murais" fica logo abaixo). `nil` até a primeira medida.
    @State private var sidebarHeight: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let session = tabs.selected?.session
        let shows = InkToolsPanelVisibility.shows(
            hasSelectedTab: session != nil, showsGallery: tabs.showsGallery, sidebarHeight: sidebarHeight ?? 0)
        // O contêiner fica na tela mesmo vazio: é ele que mede a altura. A base dele não sai do lugar quando o painel some, então
        // a medida não oscila entre mostrar e esconder.
        VStack(spacing: 0) {
            if shows, let session {
                InkToolsPanelContent(
                    ink: session.ink, canDraw: session.canDraw, canClearInk: session.canClearInk,
                    choose: { tool in
                        switch tool {
                        case .none: session.ink.deactivate()
                        case .eraser: session.selectEraser()
                        case .pen, .marker, .highlighter:
                            if let inkTool = tool.inkTool { session.selectInkTool(inkTool) }
                        }
                        // Devolve o teclado ao mural, para P, M, H, E e Esc agirem nele logo depois do clique.
                        tabs.focusBoard()
                    }
                )
                .transition(
                    reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.3), value: shows)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .global).maxY
        } action: { height in
            // A primeira medida não anima: o painel já aparece no lugar ao abrir a janela.
            var transaction = Transaction()
            transaction.disablesAnimations = sidebarHeight == nil
            withTransaction(transaction) { sidebarHeight = height }
        }
    }
}

/// O conteúdo do painel, numa view à parte: só ela relê a caixa de ferramentas a cada mudança. Recebe o que a sessão decide
/// (pode desenhar, há tinta para limpar, escolher uma ferramenta), e não a sessão inteira, para as prévias montarem o painel
/// sem um mural carregado.
private struct InkToolsPanelContent: View {
    let ink: InkToolbox
    /// Desenhar vale agora (`BoardWindowSession.canDraw`).
    let canDraw: Bool
    let canClearInk: Bool
    /// Liga a ferramenta pela sessão, que confere `canDraw` e desliga o modo de marcar cartões.
    let choose: (InkPanelTool) -> Void

    @AppStorage("inkPanelCollapsed") private var isCollapsed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !isCollapsed {
                VStack(alignment: .leading, spacing: 10) {
                    toolPicker(ink)
                    widthPicker(ink)
                    colorGrid(ink)
                    Button("Limpar Desenhos…", systemImage: "trash") { ink.isConfirmingClear = true }
                        .buttonStyle(.borderless)
                        // Com a cor própria, o botão sem borda não esmaece sozinho quando desabilitado.
                        .foregroundStyle(canDraw && canClearInk ? HierarchicalShapeStyle.secondary : .tertiary)
                        .disabled(!canClearInk)
                        .help("Apaga todos os traços deste mural, depois de confirmar")
                        .accessibilityIdentifier("ink-clear")
                }
                // Fora do mural (pasta, página de um cartão, mural só para ver) o painel fica, desabilitado, como o menu.
                .disabled(!canDraw)
                .transition(.opacity)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Desenhar")
        .accessibilityIdentifier("ink-panel")
    }

    /// "Desenhar" e o botão de recolher.
    private var header: some View {
        HStack {
            Text("Desenhar")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(
                isCollapsed ? "Mostrar Ferramentas de Desenho" : "Recolher Ferramentas de Desenho",
                systemImage: "chevron.down"
            ) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { isCollapsed.toggle() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            .help(isCollapsed ? "Mostrar as ferramentas de desenho" : "Recolher as ferramentas de desenho")
            .accessibilityIdentifier("ink-panel-toggle")
        }
    }

    /// Nenhuma, lápis, marcador, marca-texto e apagador, só com ícones, como uma barra segmentada.
    private func toolPicker(_ ink: InkToolbox) -> some View {
        let selected = InkPanelTool(mode: ink.mode)
        return SegmentRow(label: "Ferramenta") {
            ForEach(InkPanelTool.allCases) { tool in
                SegmentButton(isSelected: selected == tool, title: tool.title, help: tool.help) {
                    choose(tool)
                } content: {
                    Image(systemName: tool.systemImage)
                        .symbolVariant(selected == tool && tool != .none ? .fill : .none)
                }
                .accessibilityIdentifier(tool.accessibilityIdentifier)
            }
        }
    }

    /// Fina, média e grossa, cada uma com a linha desenhada na espessura.
    private func widthPicker(_ ink: InkToolbox) -> some View {
        SegmentRow(label: "Espessura") {
            ForEach(InkWidthLevel.allCases) { level in
                SegmentButton(isSelected: ink.widthLevel == level, title: level.title, help: "Espessura \(level.title.lowercased())") {
                    ink.setWidthLevel(level)
                } content: {
                    Capsule()
                        .fill(.primary)
                        .frame(width: 20, height: Self.sampleThickness(level))
                }
                .accessibilityIdentifier("ink-width-\(level.rawValue)")
            }
        }
    }

    /// A espessura da linha de amostra: proporcional, mas visível na fina e contida na grossa.
    private static func sampleThickness(_ level: InkWidthLevel) -> CGFloat {
        switch level {
        case .fine: 1.5
        case .medium: 3
        case .thick: 5
        }
    }

    /// As 12 cores fixas, as recentes de "Outra Cor…" e o botão para escolher outra.
    private func colorGrid(_ ink: InkToolbox) -> some View {
        // As recentes nunca repetem uma fixa (`InkToolbox.choose`), então o código da cor identifica cada bolinha.
        let swatches = InkPalette.swatches + ink.recentColors.map { InkSwatch(name: $0.displayHex, color: $0) }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 18, maximum: 18), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(swatches) { swatch in
                ColorDot(color: swatch.color, name: swatch.name, isSelected: ink.color == swatch.color) {
                    ink.choose(swatch.color)
                }
            }
            Button("Outra Cor…", systemImage: "plus.circle") { ink.isPickingColor = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.system(size: 16))
                .foregroundStyle(canDraw ? HierarchicalShapeStyle.secondary : .tertiary)
                .frame(width: 18, height: 18)
                .help("Escolher outra cor")
                .accessibilityIdentifier("ink-color-other")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cor")
    }
}

/// Uma fileira de botões com a aparência de um controle segmentado. Botões, e não um `Picker` segmentado, porque cada item
/// precisa da dica com a tecla e de um identificador próprio, que os segmentos de um `Picker` não recebem.
private struct SegmentRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(2)
            .background(.fill.quaternary, in: .rect(cornerRadius: 7))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}

private struct SegmentButton<Content: View>: View {
    let isSelected: Bool
    let title: String
    let help: String
    let action: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .opacity(isEnabled ? 1 : 0.45)
        .background {
            if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 5), tinted: true, opacity: 0.18) }
        }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A bolinha de uma cor; a escolhida ganha um anel.
private struct ColorDot: View {
    let color: InkColor
    let name: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(InkStyle.color(color))
                // O contorno fino deixa o branco visível no claro e o preto no escuro.
                .overlay { Circle().strokeBorder(.separator, lineWidth: 1) }
                .padding(isSelected ? 3 : 0)
                .overlay {
                    if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) }
                }
                .frame(width: 18, height: 18)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(color.panelIdentifier)
    }
}

#if DEBUG
/// Uma caixa de ferramentas com preferências só da prévia, e não as do app.
private func previewInk(_ tool: InkTool?) -> InkToolbox {
    let ink = InkToolbox(defaults: UserDefaults(suiteName: "MuralInkPanelPreview") ?? .standard)
    if let tool { ink.select(tool) }
    ink.choose(InkColor(red: 0x00, green: 0x7A, blue: 0xFF))
    return ink
}

#Preview("Painel de desenho", traits: .fixedLayout(width: 240, height: 520)) {
    @Previewable @State var ink = previewInk(.marker)
    @Previewable @State var folder = previewInk(nil)
    VStack(spacing: 0) {
        Spacer()
        InkToolsPanelContent(ink: ink, canDraw: true, canClearInk: true, choose: { _ in })
        // Dentro de uma pasta: o painel fica, desabilitado.
        InkToolsPanelContent(ink: folder, canDraw: false, canClearInk: false, choose: { _ in })
    }
    .frame(width: 240)
    .background(.background)
}

#Preview("Painel de desenho, escuro", traits: .fixedLayout(width: 240, height: 280)) {
    @Previewable @State var ink = previewInk(.pen)
    VStack(spacing: 0) {
        Spacer()
        InkToolsPanelContent(ink: ink, canDraw: true, canClearInk: false, choose: { _ in })
    }
    .frame(width: 240)
    .background(.background)
    .preferredColorScheme(.dark)
}
#endif
