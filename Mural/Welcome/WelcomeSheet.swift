import SwiftUI

/// A folha de boas-vindas da janela principal: cinco páginas, cada uma com uma demonstração que a pessoa pode mexer, pontos de
/// página e os botões Pular, Voltar e Continuar (Começar, na última). ← e → trocam de página; Esc pula.
struct WelcomeSheet: View {
    let onClose: () -> Void

    @State private var model: WelcomeModel
    /// O foco do teclado nasce em "Continuar", como no tutorial: o sistema o poria no primeiro controle da página.
    @FocusState private var isContinueFocused: Bool
    /// Sobe quando a folha assenta e dispara a passada de luz pelo título, uma vez por abertura.
    @State private var sheen = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(defaults: UserDefaults = .standard, startingAt page: WelcomePage = .gather, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _model = State(initialValue: WelcomeModel(defaults: defaults, startingAt: page))
    }

    var body: some View {
        VStack(spacing: 16) {
            pageContent
            footer
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .frame(width: 760, height: 540)
        .screenSheen()
        .defaultFocus($isContinueFocused, true)
        // Com a folha ainda entrando, o foco padrão não pega e cai no primeiro controle: pede de novo depois que ela assenta.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isContinueFocused = true
            sheen += 1
        }
        .onKeyPress(.leftArrow) { go { model.goToPreviousPage() } }
        .onKeyPress(.rightArrow) { go { model.goToNextPage() } }
        .onChange(of: model.index) { _, _ in
            AccessibilityNotification.Announcement("Página \(model.page.number) de \(model.pages.count): \(model.page.title)").post()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-sheet")
    }

    // MARK: Página

    /// Título, frase e demonstração trocam juntos. A transição é curta; com Reduzir Movimento, só a opacidade.
    private var pageContent: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Text(model.page.title)
                    .font(.title.weight(.semibold))
                    .modifier(TitleSheen(trigger: sheen, isEnabled: !reduceMotion))
                    .accessibilityAddTraits(.isHeader)
                Text(model.page.summary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Duas linhas reservadas: a demonstração não muda de lugar de uma página para outra.
            .frame(maxWidth: 580, minHeight: 72, alignment: .top)
            WelcomeDemo(page: model.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .id(model.page)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
    }

    // MARK: Rodapé

    private var footer: some View {
        ZStack {
            WelcomePageDots(count: model.pages.count, current: model.index)
            HStack {
                // Sempre à vista: a tela é opcional, e sair não pede nada.
                Button("Pular", action: skip)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("welcome-skip")
                Spacer()
                Button("Voltar") { go { model.goToPreviousPage() } }
                    .disabled(model.isFirstPage)
                    .accessibilityIdentifier("welcome-back")
                Button(model.continueTitle, action: continueOrFinish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .focused($isContinueFocused)
                    .accessibilityIdentifier("welcome-next")
            }
        }
    }

    // MARK: Ações

    /// Troca de página com a animação curta; devolve o resultado de `KeyPress` para as setas.
    @discardableResult
    private func go(_ change: () -> Bool) -> KeyPress.Result {
        var changed = false
        withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.25)) { changed = change() }
        return changed ? .handled : .ignored
    }

    private func continueOrFinish() {
        var finished = false
        withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.25)) { finished = model.continueOrFinish() }
        if finished { onClose() }
    }

    private func skip() {
        model.skip()
        onClose()
    }
}

#Preview("Boas-vindas") {
    WelcomeSheet(defaults: UserDefaults(suiteName: "WelcomePreview")!, onClose: {})
}
