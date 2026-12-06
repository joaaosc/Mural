import SwiftUI

/// Pílula de zoom no alto da página do cartão: tamanho do texto, ou afastar, ajustar, tamanho real e aproximar na foto e no PDF.
/// No fim dela, o quanto já se leu (PDF, nota e livro) e, na nota e no livro, o menu "Aa" com fonte, entrelinha e papel.
///
/// Mesmo desenho das pílulas de ações (`ActionPill`): um vidro só, com botões sem borda por cima, sem vidro sobre vidro. O menu
/// é o `Menu` do sistema, aberto por um botão da própria pílula. Os mesmos comandos de zoom estão no menu Visualizar (⌘= ⌘− ⌘0 e
/// Ajustar à Largura).
struct DetailZoomPill: View {
    let zoom: DetailZoomController
    /// As ferramentas de leitura do PDF (painel, duas páginas); `nil` nas prévias.
    var reading: ReadingTools?
    /// Duas páginas lado a lado no PDF (preferência global, a mesma do menu Visualizar).
    @AppStorage(ReadingTools.twoPagesKey) private var twoPages = false
    private var comfort = ReadingComfortPreference()
    /// Identifica esta pílula perante o zoom: a medida de uma pílula nova não é apagada pelo `onDisappear` da antiga.
    @State private var identity = UUID()

    var body: some View {
        HStack(spacing: 2) {
            switch zoom.target {
            case .text:
                button("Diminuir o texto", symbol: "textformat.size.smaller", shortcut: "⌘−", isEnabled: zoom.canZoomOut) {
                    zoom.zoomOut()
                }
                Button {
                    zoom.actualSize()
                } label: {
                    Text(zoom.textScale, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(minWidth: 44, minHeight: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .help("Tamanho padrão do texto (⌘0)")
                .accessibilityLabel("Tamanho padrão do texto")
                .accessibilityValue(Text(zoom.textScale, format: .percent.precision(.fractionLength(0))))
                // Com o VoiceOver, o mesmo botão também ajusta o tamanho (gestos para cima e para baixo).
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: zoom.zoomIn()
                    case .decrement: zoom.zoomOut()
                    @unknown default: break
                    }
                }
                button("Aumentar o texto", symbol: "textformat.size.larger", shortcut: "⌘=", isEnabled: zoom.canZoomIn) {
                    zoom.zoomIn()
                }
                button("Ajustar à largura", symbol: "arrow.left.and.right", shortcut: nil, isEnabled: zoom.canFitTextWidth) {
                    zoom.fitTextWidth()
                }
                .accessibilityIdentifier("detail-fit-width")
                if let reading, reading.isBook || reading.isNote {
                    // O livro e a nota abertos têm sumário e busca no painel, como o PDF: o mesmo botão, com o estado no RÓTULO.
                    button(
                        reading.isPanelOpen ? "Ocultar painel de leitura" : "Mostrar painel de leitura",
                        symbol: "sidebar.trailing", shortcut: "⌃⌘I"
                    ) {
                        reading.togglePanel()
                    }
                    .accessibilityIdentifier("detail-panel-toggle")
                }
            case .image, .pdf:
                button("Afastar", symbol: "minus.magnifyingglass", shortcut: "⌘−", isEnabled: zoom.canZoomOut) {
                    zoom.zoomOut()
                }
                button("Ajustar à página", symbol: "arrow.up.left.and.down.right.magnifyingglass", shortcut: nil) {
                    zoom.fit()
                }
                button("Tamanho real", symbol: "1.magnifyingglass", shortcut: "⌘0") {
                    zoom.actualSize()
                }
                button("Aproximar", symbol: "plus.magnifyingglass", shortcut: "⌘=", isEnabled: zoom.canZoomIn) {
                    zoom.zoomIn()
                }
                if zoom.target == .pdf, let reading {
                    // Estado no RÓTULO: o título diz o que o clique faz agora.
                    button(
                        reading.isPanelOpen ? "Ocultar painel de leitura" : "Mostrar painel de leitura",
                        symbol: "sidebar.trailing", shortcut: "⌃⌘I"
                    ) {
                        reading.togglePanel()
                    }
                    .accessibilityIdentifier("detail-panel-toggle")
                    button(
                        twoPages ? "Mostrar uma página" : "Mostrar duas páginas",
                        symbol: twoPages ? "rectangle.split.2x1.fill" : "rectangle.split.2x1", shortcut: nil,
                        isEnabled: reading.canToggleTwoPages
                    ) {
                        twoPages.toggle()
                    }
                    .accessibilityIdentifier("detail-two-pages")
                }
            case .none:
                EmptyView()
            }
            if let progress = zoom.progress.value {
                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 4)
                progressLabel(progress)
                if progress.showsComfortMenu { comfortMenu(showsPaper: progress.appliesPaper) }
            }
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, 6)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(zoom.target == .text ? "Tamanho do texto" : "Zoom")
        .accessibilityIdentifier("detail-zoom-pill")
        // A fileira de etiquetas da página reserva o espaço pela largura real da pílula (muda só quando o conteúdo dela muda).
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            zoom.updatePillWidth(width, owner: identity)
        }
        .onDisappear { zoom.clearPillWidth(owner: identity) }
    }

    /// O texto do progresso reserva a largura do mais largo (a posição no fim) e usa dígitos de largura fixa: a pílula não pula
    /// a cada número. O estado vai no RÓTULO de um elemento só, montado por fora do vidro.
    private func progressLabel(_ progress: ReadingProgressValue) -> some View {
        ZStack {
            Text(progress.sizingText).hidden()
            Text(progress.text)
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.spokenLabel)
        .accessibilityIdentifier(progress.accessibilityID)
    }

    /// "Aa": fonte, entrelinha e, no livro, o papel. Cada grupo é um seletor embutido no menu do sistema (marca na escolha atual).
    /// O livro tem preferências próprias de fonte e entrelinha, com "Original" (a da editora) no começo e como padrão.
    private func comfortMenu(showsPaper: Bool) -> some View {
        Menu {
            Section("Fonte") {
                if showsPaper {
                    Picker("Fonte", selection: comfort.$bookFont) {
                        ForEach(BookFont.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } else {
                    Picker("Fonte", selection: comfort.$fontDesign) {
                        ForEach(ReadingFontDesign.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            Section("Entrelinha") {
                if showsPaper {
                    Picker("Entrelinha", selection: comfort.$bookLineSpacing) {
                        ForEach(BookLineSpacing.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } else {
                    Picker("Entrelinha", selection: comfort.$lineSpacing) {
                        ForEach(ReadingLineSpacing.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            if showsPaper {
                Section("Papel") {
                    Picker("Papel", selection: comfort.$paper) {
                        ForEach(ReadingPaper.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
        } label: {
            Label("Aparência do texto", systemImage: "textformat")
                .labelStyle(.iconOnly)
                .frame(width: 34, height: 30)
                .contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.primary)
        .help(showsPaper ? "Fonte, entrelinha e papel do texto" : "Fonte e entrelinha do texto")
        .accessibilityIdentifier("detail-comfort-menu")
    }

    private func button(
        _ title: LocalizedStringResource, symbol: String, shortcut: String?, isEnabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 34, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .opacity(isEnabled ? 1 : 0.35)
        .disabled(!isEnabled)
        .help(shortcut.map { "\(String(localized: title)) (\($0))" } ?? String(localized: title))
    }
}
