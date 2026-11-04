import MuralKit
import SwiftUI

/// Quando o painel de desenho aparece no rodapé da barra lateral.
nonisolated enum InkToolsPanelVisibility {
    /// A altura mínima, em pontos, do topo da janela até a linha "N murais" para o painel aberto aparecer. Aberto, o painel ocupa
    /// uns 266 pt (título, ferramentas, formas, espessura, três linhas de cores e "Limpar Desenhos…"); com 556 pt sobram perto
    /// de 250 pt para a busca e a lista de murais, umas quatro linhas. Abaixo disso a lista vale mais que o painel, e o menu
    /// Desenhar continua com tudo.
    static let minimumSidebarHeight: CGFloat = 556
    /// O mesmo limiar com o painel recolhido: ele ocupa só a linha do título (uns 40 pt), então a lista fica com os mesmos
    /// ~250 pt numa janela 226 pt mais baixa.
    static let minimumCollapsedSidebarHeight: CGFloat = 330

    /// Se a barra lateral é alta o bastante para o painel aberto e para o recolhido. Muda só quando a altura cruza um dos dois
    /// limiares: é o que o painel mede, e não a altura crua, para não refazer a barra a cada ponto de redimensionamento da janela.
    struct Room: Equatable {
        let fitsOpen: Bool
        let fitsCollapsed: Bool

        /// - Parameter sidebarHeight: do topo da janela até a base do painel.
        init(sidebarHeight: CGFloat) {
            fitsOpen = sidebarHeight >= InkToolsPanelVisibility.minimumSidebarHeight
            fitsCollapsed = sidebarHeight >= InkToolsPanelVisibility.minimumCollapsedSidebarHeight
        }

        func fits(isCollapsed: Bool) -> Bool {
            isCollapsed ? fitsCollapsed : fitsOpen
        }
    }

    /// O painel aparece com um mural aberto na aba ativa, sem a galeria na frente e com a barra alta o bastante para o painel
    /// como ele está (aberto ou recolhido). `room` é `nil` até a primeira medida.
    ///
    /// Dentro de uma pasta, na página de um cartão ou num mural só para ver ele continua na tela, desabilitado: a barra lateral
    /// não muda de tamanho a cada entrada numa pasta.
    static func shows(hasSelectedTab: Bool, showsGallery: Bool, room: Room?, isCollapsed: Bool) -> Bool {
        hasSelectedTab && !showsGallery && (room?.fits(isCollapsed: isCollapsed) ?? false)
    }
}

/// A escolha do seletor de ferramenta: nenhuma, uma das três de desenho ou o apagador.
enum InkPanelTool: Hashable, CaseIterable, Identifiable {
    case noTool
    case pen
    case marker
    case highlighter
    case eraser

    var id: Self { self }

    /// O item do seletor para o modo da caixa de ferramentas; `nil` com uma forma ou Ligar Cartões ativa (fica marcada na fileira
    /// das formas).
    init?(mode: InkToolbox.Mode?) {
        switch mode {
        case nil: self = .noTool
        case .erase: self = .eraser
        case .draw(.pen): self = .pen
        case .draw(.marker): self = .marker
        case .draw(.highlighter): self = .highlighter
        case .shape, .connect: return nil
        }
    }

    /// A ferramenta de desenho deste item; `nil` para nenhuma e para o apagador.
    var inkTool: InkTool? {
        switch self {
        case .pen: .pen
        case .marker: .marker
        case .highlighter: .highlighter
        case .noTool, .eraser: nil
        }
    }

    var title: String {
        switch self {
        case .noTool: InkWording.noTool
        case .eraser: InkWording.eraser
        case .pen, .marker, .highlighter: inkTool?.menuTitle ?? ""
        }
    }

    /// A dica com a tecla do menu Desenhar: "Lápis (P)".
    var help: String {
        switch self {
        case .noTool: InkWording.help(title, key: InkWording.noToolKeyName)
        case .eraser: InkWording.help(title, key: String(InkWording.eraserKey).uppercased())
        case .pen, .marker, .highlighter: InkWording.help(title, key: String(inkTool?.shortcutKey ?? " ").uppercased())
        }
    }

    var systemImage: String {
        switch self {
        case .noTool: "pointer.arrow"
        case .eraser: "eraser"
        case .pen, .marker, .highlighter: inkTool?.systemImage ?? "pencil.tip"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .noTool: "ink-tool-none"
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

/// O painel de desenho no rodapé da barra lateral: o mesmo que o menu Desenhar, à mão. A ferramenta, a cor e a espessura são
/// as da `InkToolbox` da aba ativa; o painel só guarda se está recolhido.
///
/// Some sem mural aberto, com a galeria na frente e em janela baixa (`InkToolsPanelVisibility`).
struct InkToolsPanel: View {
    let tabs: MuralTabs

    /// Se a barra é alta o bastante para o painel aberto e para o recolhido. `nil` até a primeira medida.
    @State private var room: InkToolsPanelVisibility.Room?
    @AppStorage("inkPanelCollapsed") private var isCollapsed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let session = tabs.selected?.session
        let shows = InkToolsPanelVisibility.shows(
            hasSelectedTab: session != nil, showsGallery: tabs.showsGallery, room: room, isCollapsed: isCollapsed)
        // O contêiner fica na tela mesmo vazio: é ele que mede a altura. A base dele não sai do lugar quando o painel some, então
        // a medida não oscila entre mostrar e esconder.
        VStack(spacing: 0) {
            if shows, let session {
                InkToolsPanelContent(
                    ink: session.ink, canDraw: session.canDraw, canClearInk: session.canClearInk, isCollapsed: $isCollapsed,
                    choose: { tool in
                        switch tool {
                        case .noTool: session.ink.deactivate()
                        case .eraser: session.selectEraser()
                        case .pen, .marker, .highlighter:
                            if let inkTool = tool.inkTool { session.selectInkTool(inkTool) }
                        }
                    },
                    chooseShape: { session.selectInkShape($0) },
                    chooseConnect: { session.selectConnectTool() },
                    // Cada ação de desenho devolve o teclado ao mural, para as teclas das ferramentas e das formas e o Esc agirem
                    // nele logo depois do clique.
                    // Recolher o painel não: é mexer na barra lateral, não no desenho.
                    focusBoard: { tabs.focusBoard() }
                )
                .transition(
                    reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.3), value: shows)
        .onGeometryChange(for: InkToolsPanelVisibility.Room.self) { proxy in
            InkToolsPanelVisibility.Room(sidebarHeight: proxy.frame(in: .global).maxY)
        } action: { newRoom in
            // A primeira medida não anima: o painel já aparece no lugar ao abrir a janela.
            var transaction = Transaction()
            transaction.disablesAnimations = room == nil
            withTransaction(transaction) { room = newRoom }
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
    @Binding var isCollapsed: Bool
    /// Liga a ferramenta pela sessão, que confere `canDraw` e desliga o modo de marcar cartões.
    let choose: (InkPanelTool) -> Void
    /// Liga uma forma pela sessão, com as mesmas conferências.
    let chooseShape: (InkShapes.Kind) -> Void
    /// Liga a ferramenta Ligar Cartões pela sessão, com as mesmas conferências. As prévias não precisam dela.
    var chooseConnect: () -> Void = {}
    /// Devolve o teclado ao mural depois de uma ação de desenho.
    let focusBoard: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !isCollapsed {
                VStack(alignment: .leading, spacing: 10) {
                    toolPicker(ink)
                    shapePicker(ink)
                    widthPicker(ink)
                    colorGrid(ink)
                    Button("Limpar Desenhos…", systemImage: "trash") { perform { ink.isConfirmingClear = true } }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .dimmedWhenDisabled()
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
        // Contêiner sem rótulo próprio: o título "Desenhar", marcado como cabeçalho, já o nomeia para o VoiceOver.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ink-panel")
    }

    /// Faz a ação de desenho e devolve o teclado ao mural.
    private func perform(_ action: () -> Void) {
        action()
        focusBoard()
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
                    perform { choose(tool) }
                } content: {
                    Image(systemName: tool.systemImage)
                        .symbolVariant(selected == tool && tool != .noTool ? .fill : .none)
                }
                .accessibilityIdentifier(tool.accessibilityIdentifier)
            }
        }
    }

    /// Linha, seta, retângulo, elipse e curva, só com ícones, na mesma barra segmentada das ferramentas.
    private func shapePicker(_ ink: InkToolbox) -> some View {
        SegmentRow(label: "Formas") {
            ForEach(InkShapes.Kind.allCases) { shape in
                let isSelected = ink.shape == shape
                SegmentButton(
                    isSelected: isSelected, title: shape.menuTitle,
                    help: InkWording.help(shape.menuTitle, key: String(shape.shortcutKey).uppercased())
                ) {
                    perform { chooseShape(shape) }
                } content: {
                    Image(systemName: shape.systemImage)
                        .symbolVariant(isSelected ? .fill : .none)
                }
                .accessibilityIdentifier("ink-shape-\(shape.rawValue)")
            }
            // Ligar Cartões não é uma forma, mas age do mesmo jeito (arrastar de um ponto a outro) e cabe na mesma fileira.
            let isConnecting = ink.isConnecting
            SegmentButton(
                isSelected: isConnecting, title: InkWording.connect,
                help: InkWording.help(InkWording.connect, key: String(InkWording.connectKey).uppercased())
            ) {
                perform { chooseConnect() }
            } content: {
                Image(systemName: InkWording.connectSystemImage)
                    .symbolVariant(isConnecting ? .fill : .none)
            }
            .accessibilityIdentifier("ink-shape-connect")
        }
    }

    /// Fina, média e grossa, cada uma com a linha desenhada na espessura.
    private func widthPicker(_ ink: InkToolbox) -> some View {
        SegmentRow(label: "Espessura") {
            ForEach(InkWidthLevel.allCases) { level in
                SegmentButton(isSelected: ink.widthLevel == level, title: level.title, help: "Espessura \(level.title.lowercased())") {
                    perform { ink.setWidthLevel(level) }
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
        let side = ColorDot.target
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: side, maximum: side), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(swatches) { swatch in
                ColorDot(swatch: swatch, isSelected: ink.color == swatch.color) {
                    perform { ink.choose(swatch.color) }
                }
            }
            Button("Outra Cor…", systemImage: "plus.circle") { perform { InkColorPanel.shared.show(for: ink) } }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .dimmedWhenDisabled()
                .frame(width: side, height: side)
                .contentShape(.rect)
                .help("Escolher outra cor")
                .accessibilityIdentifier("ink-color-other")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cor")
    }
}

extension View {
    /// Esmaece o controle quando o ambiente o desabilita (`.disabled`). O estilo simples e o sem borda com cor própria não
    /// esmaecem sozinhos: este é o único lugar que decide como o painel mostra o desabilitado.
    fileprivate func dimmedWhenDisabled() -> some View {
        modifier(DimmedWhenDisabled())
    }
}

private struct DimmedWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.opacity(isEnabled ? 1 : 0.45)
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

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .dimmedWhenDisabled()
        .background {
            if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 5), tinted: true, opacity: 0.18) }
        }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A bolinha de uma cor: 18 pt à vista, num alvo de 22 pt; a escolhida ganha um anel.
private struct ColorDot: View {
    /// O lado do alvo do clique, em pontos.
    static let target: CGFloat = 22

    let swatch: InkSwatch
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // A cor gravada, e não a desenhada: no escuro o preto sai branco no mural (`InkStyle`), mas a bolinha continua preta,
            // senão Preto e Branco virariam duas bolinhas brancas lado a lado.
            Circle()
                .fill(InkStyle.color(swatch.color))
                // O contorno deixa o branco visível no claro e o preto no escuro.
                .overlay { Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1) }
                .padding(isSelected ? 3 : 0)
                .overlay {
                    if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) }
                }
                .frame(width: 18, height: 18)
                .frame(width: Self.target, height: Self.target)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dimmedWhenDisabled()
        .help(swatch.name)
        .accessibilityLabel(swatch.accessibilityName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(swatch.color.panelIdentifier)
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
    @Previewable @State var isCollapsed = false
    VStack(spacing: 0) {
        Spacer()
        InkToolsPanelContent(
            ink: ink, canDraw: true, canClearInk: true, isCollapsed: $isCollapsed, choose: { _ in }, chooseShape: { _ in },
            focusBoard: {})
        // Dentro de uma pasta: o painel fica, desabilitado.
        InkToolsPanelContent(
            ink: folder, canDraw: false, canClearInk: false, isCollapsed: .constant(false), choose: { _ in }, chooseShape: { _ in },
            focusBoard: {})
    }
    .frame(width: 240)
    .background(.background)
}

#Preview("Painel de desenho, escuro", traits: .fixedLayout(width: 240, height: 280)) {
    @Previewable @State var ink = previewInk(.pen)
    VStack(spacing: 0) {
        Spacer()
        InkToolsPanelContent(
            ink: ink, canDraw: true, canClearInk: false, isCollapsed: .constant(false), choose: { _ in }, chooseShape: { _ in },
            focusBoard: {})
    }
    .frame(width: 240)
    .background(.background)
    .preferredColorScheme(.dark)
}
#endif
