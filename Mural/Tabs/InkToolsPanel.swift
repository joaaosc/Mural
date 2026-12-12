import MuralKit
import SwiftUI

/// O que a aba Desenhar mostra: as ferramentas ou o motivo de elas não estarem à mão.
nonisolated enum InkPanelAvailability: Equatable {
    case ready
    /// Sem aba aberta ou com a galeria na frente: não há mural para desenhar.
    case noBoard
    /// Dentro de uma pasta ou na página de um cartão, ou num mural só para ver.
    case unavailable

    init(hasSelectedTab: Bool, showsGallery: Bool, canDraw: Bool) {
        if !hasSelectedTab || showsGallery {
            self = .noBoard
        } else {
            self = canDraw ? .ready : .unavailable
        }
    }

    var message: String? {
        switch self {
        case .ready: nil
        case .noBoard: String(localized: "Abra um mural para desenhar", comment: "Painel Desenhar sem mural ativo")
        case .unavailable:
            String(localized: "O desenho fica no mural, fora de pastas e páginas.", comment: "Painel Desenhar indisponível nesta página")
        }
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
        case .noTool: InkWording.cursor
        case .eraser: InkWording.eraser
        case .pen, .marker, .highlighter: inkTool?.menuTitle ?? ""
        }
    }

    /// A tecla que liga a ferramenta, como aparece à direita da linha.
    var keyName: String {
        switch self {
        case .noTool: InkWording.noToolKeyName
        case .eraser: String(InkWording.eraserKey).uppercased()
        case .pen, .marker, .highlighter: String(inkTool?.shortcutKey ?? " ").uppercased()
        }
    }

    /// A dica com a tecla do menu Desenhar: "Lápis (P)".
    var help: String {
        let key =
            switch self {
            case .noTool: InkWording.noToolKeyName
            case .eraser: String(InkWording.eraserKey).uppercased()
            case .pen, .marker, .highlighter: String(inkTool?.shortcutKey ?? " ").uppercased()
            }
        return String(localized: "\(title) (\(key))", comment: "Dica da ferramenta de desenho com sua tecla de atalho")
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
/// A aba Desenhar da barra lateral: instrução, ferramentas, formas, traço, cor e "Limpar Desenhos…" de cima para baixo, numa
/// coluna que rola. A ferramenta, a cor e a espessura são as da `InkToolbox` da aba ativa.
///
/// Sem mural aberto, com a galeria na frente ou dentro de uma pasta, no lugar das seções entra uma explicação
/// (`InkPanelAvailability`).
struct InkToolsPanel: View {
    let tabs: MuralTabs

    var body: some View {
        let session = tabs.selected?.session
        let availability = InkPanelAvailability(
            hasSelectedTab: session != nil, showsGallery: tabs.showsGallery, canDraw: session?.canDraw ?? false)
        Group {
            if availability == .ready, let session {
                InkToolsPanelContent(
                    ink: session.ink, canClearInk: session.canClearInk,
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
                    focusBoard: { tabs.focusBoard() }
                )
            } else {
                InkPanelEmptyState(availability: availability)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ink-panel")
    }
}

/// O motivo de não haver ferramentas à mão.
private struct InkPanelEmptyState: View {
    let availability: InkPanelAvailability

    var body: some View {
        if availability == .noBoard {
            ContentUnavailableView("Abra um mural para desenhar", systemImage: "pencil.tip")
        } else {
            ContentUnavailableView {
                Label("Sem desenho aqui", systemImage: "pencil.slash")
            } description: {
                Text(availability.message ?? "")
            }
        }
    }
}

/// O conteúdo do painel, numa view à parte: só ela relê a caixa de ferramentas a cada mudança. Recebe o que a sessão decide
/// (há tinta para limpar, escolher uma ferramenta), e não a sessão inteira, para as prévias montarem o painel sem um mural
/// carregado.
private struct InkToolsPanelContent: View {
    let ink: InkToolbox
    let canClearInk: Bool
    /// Liga a ferramenta pela sessão, que confere `canDraw` e desliga o modo de marcar cartões.
    let choose: (InkPanelTool) -> Void
    /// Liga uma forma pela sessão, com as mesmas conferências.
    let chooseShape: (InkShapes.Kind) -> Void
    /// Liga a ferramenta Ligar Cartões pela sessão, com as mesmas conferências. As prévias não precisam dela.
    var chooseConnect: () -> Void = {}
    /// Devolve o teclado ao mural depois de uma ação de desenho.
    let focusBoard: () -> Void
    @AppStorage(InkToolbox.Key.letterShortcutsEnabled) private var letterShortcutsEnabled = true

    var body: some View {
        ScrollView {
            // O que se usa a cada traço (ferramenta, forma, cor) vem antes da dobra numa janela de 800 pt; ligar cartões e
            // limpar, raros, ficam embaixo (limpar, destrutivo, por último).
            VStack(alignment: .leading, spacing: 14) {
                instruction
                InkPanelSection(String(localized: "Ferramentas", comment: "Seção do painel Desenhar com as ferramentas disponíveis")) {
                    tools
                }
                InkPanelSection(String(localized: "Formas", comment: "Seção do painel Desenhar com as formas")) { shapes }
                InkPanelSection(String(localized: "Cor", comment: "Seção do painel Desenhar com as cores")) { colors }
                InkPanelSection(String(localized: "Traço", comment: "Seção do painel Desenhar com a espessura do traço")) { stroke }
                InkPanelSection(String(localized: "Ligar cartões", comment: "Seção do painel Desenhar com a ferramenta de ligação")) {
                    connect
                }
                Button("Limpar Desenhos…", systemImage: "trash", role: .destructive) {
                    perform { ink.isConfirmingClear = true }
                }
                .buttonStyle(PanelButtonStyle())
                .disabled(!canClearInk)
                .help("Apaga todos os traços deste mural, depois de confirmar")
                .accessibilityIdentifier("ink-clear")
            }
            .padding(.horizontal, 16)
            .padding(.top, ScrollDissolve.restingTopInset + 4)
            .padding(.bottom, ScrollDissolve.restingBottomInset)
        }
        .dissolvesUnderFixedBars()
        .scrollBounceBehavior(.basedOnSize)
    }

    /// Faz a ação de desenho e devolve o teclado ao mural.
    private func perform(_ action: () -> Void) {
        action()
        focusBoard()
    }

    /// Como usar a ferramenta de agora. Muda com ela: clicar no botão não desenha nada, é preciso manter o botão do mouse
    /// pressionado e arrastar no mural.
    private var instruction: some View {
        let instruction = InkWording.instruction(
            for: ink.mode, pendingShape: ink.hasPendingShape, canContinueCurve: ink.canContinuePendingCurve,
            letterShortcutsEnabled: letterShortcutsEnabled)
        return Label {
            Text(instruction)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "hand.draw")
                .foregroundStyle(.tint)
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 8))
        // O texto vai no RÓTULO: no macOS o texto combinado dos filhos de um elemento que não é controle não chega ao
        // VoiceOver como rótulo nem ao XCUITest.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(instruction)
        .accessibilityIdentifier("ink-instruction")
    }

    /// Cursor, lápis, marcador, marca-texto e apagador: ícone, nome e tecla.
    private var tools: some View {
        let selected = InkPanelTool(mode: ink.mode)
        return VStack(spacing: 2) {
            ForEach(InkPanelTool.allCases) { tool in
                let showsKey = letterShortcutsEnabled || tool == .noTool
                InkToolRow(
                    isSelected: selected == tool, title: tool.title, systemImage: tool.systemImage,
                    key: showsKey ? tool.keyName : nil, help: showsKey ? tool.help : tool.title
                ) {
                    perform { choose(tool) }
                }
                .accessibilityIdentifier(tool.accessibilityIdentifier)
            }
        }
    }

    /// Linha, seta, retângulo, elipse e curva, em três colunas com o nome embaixo do ícone.
    private var shapes: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(InkShapes.Kind.allCases) { shape in
                let isSelected = ink.shape == shape
                InkShapeCell(
                    isSelected: isSelected, title: shape.menuTitle, systemImage: shape.systemImage,
                    help: letterShortcutsEnabled
                        ? String(
                            localized: "\(shape.menuTitle) (\(String(shape.shortcutKey).uppercased()))",
                            comment: "Dica da forma com sua tecla de atalho")
                        : shape.menuTitle
                ) {
                    perform { chooseShape(shape) }
                }
                .accessibilityIdentifier("ink-shape-\(shape.rawValue)")
            }
        }
    }

    /// Ligar Cartões não é tinta (não deixa traço no mural): fica fora das formas, com a frase que diz o que faz.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 4) {
            InkToolRow(
                isSelected: ink.isConnecting, title: InkWording.connect, systemImage: InkWording.connectSystemImage,
                key: letterShortcutsEnabled ? String(InkWording.connectKey).uppercased() : nil,
                help: letterShortcutsEnabled
                    ? String(
                        localized: "\(InkWording.connect) (\(String(InkWording.connectKey).uppercased()))",
                        comment: "Dica da ferramenta Ligar Cartões com sua tecla de atalho")
                    : InkWording.connect
            ) {
                perform { chooseConnect() }
            }
            .accessibilityIdentifier("ink-shape-connect")
            Text(InkWording.connectSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
        }
    }

    /// Fina, média e grossa, cada uma com a linha desenhada na espessura, e uma amostra do traço de agora.
    private var stroke: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(InkWidthLevel.allCases) { level in
                    InkWidthButton(isSelected: ink.widthLevel == level, level: level) {
                        perform { ink.setWidthLevel(level) }
                    }
                    .accessibilityIdentifier("ink-width-\(level.rawValue)")
                }
            }
            InkStrokeSample(ink: ink)
        }
    }

    /// As 12 cores fixas, as recentes e o botão do painel de cores do sistema.
    private var colors: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkColorDots(colors: InkPalette.swatches, current: ink.color) { color in
                perform { ink.choose(color) }
            }
            if !ink.recentColors.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recentes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    InkColorDots(
                        colors: ink.recentColors.map { InkSwatch(name: $0.displayHex, color: $0) }, current: ink.color
                    ) { color in
                        perform { ink.choose(color) }
                    }
                }
            }
            Button {
                perform { InkColorPanel.shared.show(for: ink) }
            } label: {
                Label {
                    Text("Outras Cores…")
                } icon: {
                    Circle()
                        .fill(InkStyle.color(ink.color))
                        .overlay { Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1) }
                        .frame(width: 14, height: 14)
                }
            }
            .buttonStyle(PanelButtonStyle())
            .help("Abre o painel de cores do sistema")
            .accessibilityIdentifier("ink-color-other")
        }
    }
}

/// Um título de seção com o conteúdo embaixo.
private struct InkPanelSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// Uma linha com ícone, nome visível e tecla à direita; a ativa fica destacada.
private struct InkToolRow: View {
    let isSelected: Bool
    let title: String
    let systemImage: String
    let key: String?
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .symbolVariant(isSelected ? .fill : .none)
                    .frame(width: 20)
                Text(title)
                Spacer(minLength: 4)
                if let key {
                    Text(key)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 4))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .background {
            if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 6), tinted: true, opacity: 0.18) }
        }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Uma forma da grade: ícone e nome.
private struct InkShapeCell: View {
    let isSelected: Bool
    let title: String
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .symbolVariant(isSelected ? .fill : .none)
                    .frame(height: 22)
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .background {
            if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 6), tinted: true, opacity: 0.18) }
        }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Fina, média ou grossa: a linha na espessura e o nome embaixo.
private struct InkWidthButton: View {
    let isSelected: Bool
    let level: InkWidthLevel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Capsule()
                    .frame(width: 28, height: Self.sampleThickness(level))
                    .frame(height: 8)
                Text(level.title)
                    .font(.caption)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .background {
            if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 6), tinted: true, opacity: 0.18) }
        }
        .help("Espessura \(level.title.lowercased())")
        .accessibilityLabel(level.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A espessura da linha de amostra: proporcional, mas visível na fina e contida na grossa.
    private static func sampleThickness(_ level: InkWidthLevel) -> CGFloat {
        switch level {
        case .fine: 1.5
        case .medium: 3
        case .thick: 6
        }
    }
}

/// Um traço de exemplo na cor, na espessura e na ferramenta de agora (o marca-texto sai translúcido, como no mural).
private struct InkStrokeSample: View {
    let ink: InkToolbox
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 16, y: size.height * 0.6))
            path.addCurve(
                to: CGPoint(x: size.width - 16, y: size.height * 0.4),
                control1: CGPoint(x: size.width * 0.35, y: size.height * 0.05),
                control2: CGPoint(x: size.width * 0.65, y: size.height * 0.95))
            let base = InkStyle.color(ink.color, in: colorScheme)
            let color = ink.strokeTool == .highlighter ? base.opacity(InkStyle.highlighterOpacity) : base
            context.stroke(path, with: .color(color), style: InkStyle.strokeStyle(for: ink.strokeTool, width: ink.width))
        }
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .background(.background, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
        .accessibilityHidden(true)
    }
}

/// Uma grade de bolinhas de cor; a atual ganha um anel.
private struct InkColorDots: View {
    let colors: [InkSwatch]
    let current: InkColor
    let choose: (InkColor) -> Void

    var body: some View {
        let side = ColorDot.target
        LazyVGrid(columns: [GridItem(.adaptive(minimum: side, maximum: side), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(colors) { swatch in
                ColorDot(swatch: swatch, isSelected: current == swatch.color) { choose(swatch.color) }
            }
        }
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
        .help(swatch.name)
        .accessibilityLabel(swatch.accessibilityName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(swatch.color.panelIdentifier)
    }
}

#if DEBUG
/// Uma caixa de ferramentas com preferências só da prévia, e não as do app.
private func previewInk(_ tool: InkTool?, recents: Bool = false) -> InkToolbox {
    let ink = InkToolbox(defaults: UserDefaults(suiteName: "MuralInkPanelPreview") ?? .standard)
    if let tool { ink.select(tool) }
    ink.choose(InkColor(red: 0x00, green: 0x7A, blue: 0xFF))
    if recents {
        ink.rememberRecent(InkColor(red: 0x12, green: 0x34, blue: 0x56))
        ink.rememberRecent(InkColor(red: 0xAB, green: 0xCD, blue: 0x10))
    }
    return ink
}

#Preview("Desenhar, claro, caneta", traits: .fixedLayout(width: 240, height: 800)) {
    @Previewable @State var ink = previewInk(.pen, recents: true)
    InkToolsPanelContent(ink: ink, canClearInk: true, choose: { _ in }, chooseShape: { _ in }, focusBoard: {})
        .frame(width: 240)
        .background(.background)
}

#Preview("Desenhar, escuro, marca-texto", traits: .fixedLayout(width: 240, height: 800)) {
    @Previewable @State var ink = previewInk(.highlighter)
    InkToolsPanelContent(ink: ink, canClearInk: false, choose: { _ in }, chooseShape: { _ in }, focusBoard: {})
        .frame(width: 240)
        .background(.background)
        .preferredColorScheme(.dark)
}

#Preview("Desenhar, janela baixa", traits: .fixedLayout(width: 240, height: 360)) {
    @Previewable @State var ink = previewInk(nil)
    InkToolsPanelContent(ink: ink, canClearInk: false, choose: { _ in }, chooseShape: { _ in }, focusBoard: {})
        .frame(width: 240)
        .background(.background)
}

#Preview("Desenhar, sem mural", traits: .fixedLayout(width: 240, height: 360)) {
    InkPanelEmptyState(availability: .noBoard)
        .frame(width: 240)
        .background(.background)
}

#Preview("Desenhar, pasta ou página", traits: .fixedLayout(width: 240, height: 360)) {
    InkPanelEmptyState(availability: .unavailable)
        .frame(width: 240)
        .background(.background)
        .preferredColorScheme(.dark)
}
#endif
