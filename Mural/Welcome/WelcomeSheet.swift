import Foundation
import SwiftUI

/// A folha de boas-vindas da janela principal: quatro páginas enxutas com palco interativo em sangria total, controles
/// flutuantes em Liquid Glass e indicador de páginas expansível. ← e → trocam de página; Esc pula; Return avança/conclui.
struct WelcomeSheet: View {
    let onClose: () -> Void

    @State private var model: WelcomeModel
    @State private var hasSettledInitialFocus = false
    /// Foco capturado antes da troca de página, pois desabilitar "Voltar" na 1ª página pode limpar `@FocusState` antes da tarefa.
    @State private var focusBeforePageTurn: Control?
    /// O foco do teclado nasce no botão principal ("Continuar"/"Começar"), não no botão de pular nem nos controles do palco.
    @FocusState private var focusedControl: Control?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Control: Hashable {
        case back, next
    }

    /// Transfere o foco para o botão principal só quando "Voltar" acabou de ser desabilitado na primeira página.
    static func targetFocusAfterPageChange(current: Control?, isFirstPage: Bool) -> Control? {
        if isFirstPage, current == .back { return .next }
        return current
    }

    private static let sheetWidth: CGFloat = 760
    private static let sheetHeight: CGFloat = 560
    private static let stageHeight: CGFloat = 360

    init(
        defaults: UserDefaults = AppearancePreferences.appDefaults,
        startingAt page: WelcomePage = .workspace, onClose: @escaping () -> Void
    ) {
        self.onClose = onClose
        _model = State(initialValue: WelcomeModel(defaults: defaults, startingAt: page))
    }

    var body: some View {
        VStack(spacing: 0) {
            stageSection
            editorialPanel
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: Self.sheetWidth, height: Self.sheetHeight)
        .defaultFocus($focusedControl, .next)
        // Com a folha ainda entrando, o foco padrão pode cair no primeiro controle: pede só na abertura se nada recebeu foco,
        // e ao voltar até a 1ª página transfere o foco caso estivesse no botão "Voltar" recém-desabilitado.
        .task(id: model.index) {
            if !hasSettledInitialFocus {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard !Task.isCancelled else { return }
                hasSettledInitialFocus = true
                if focusedControl == nil {
                    focusedControl = .next
                }
            } else {
                let priorFocus = focusBeforePageTurn ?? focusedControl
                focusBeforePageTurn = nil
                await Task.yield()
                guard !Task.isCancelled else { return }
                let target = Self.targetFocusAfterPageChange(current: priorFocus, isFirstPage: model.isFirstPage)
                if target != priorFocus, target != focusedControl {
                    focusedControl = target
                }
            }
        }
        .onKeyPress(.leftArrow) { go { model.goToPreviousPage() } }
        .onKeyPress(.rightArrow) { go { model.goToNextPage() } }
        .onChange(of: model.index) { _, _ in
            AccessibilityNotification.Announcement(
                String(
                    localized: "Página \(model.page.number) de \(model.pages.count): \(model.page.title)",
                    comment: "Aviso falado ao trocar de página nas boas-vindas; inclui número, total e título da página."
                )
            ).post()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome-sheet")
    }

    // MARK: Palco interativo (metade superior em sangria total)

    private var stageSection: some View {
        ZStack(alignment: .top) {
            WelcomeDemo(page: model.page)
                .id(model.page)
                .transition(stageTransition)

            topGlassControls
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.stageHeight)
        .clipped()
    }

    /// Controles de navegação flutuantes em Liquid Glass sobre o topo do palco (sempre com rótulos fora do vidro).
    private var topGlassControls: some View {
        HStack {
            Button {
                go { model.goToPreviousPage() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .disabled(model.isFirstPage)
            .focused($focusedControl, equals: .back)
            .accessibilityLabel("Voltar")
            .accessibilityIdentifier("welcome-back")
            .help("Página anterior")

            Spacer()

            // Sempre à vista: a experiência é opcional, e sair nunca exige confirmação.
            Button("Pular", action: skip)
                .buttonStyle(.glass)
                .controlSize(.regular)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("welcome-skip")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    // MARK: Painel editorial inferior

    private var editorialPanel: some View {
        VStack(spacing: 12) {
            WelcomePageDots(count: model.pages.count, current: model.index) { target in
                go { model.go(to: target) }
            }

            VStack(spacing: 6) {
                Text(model.page.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(model.page.summary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Altura reservada para 2 linhas de resumo: o botão principal não salta de posição entre páginas.
            .frame(maxWidth: 560, minHeight: 74, alignment: .top)
            .id(model.page)
            .transition(.opacity)

            Button(action: continueOrFinish) {
                Text(model.continueTitle)
                    .font(.headline)
                    .frame(minWidth: 196)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .focused($focusedControl, equals: .next)
            .accessibilityIdentifier("welcome-next")
        }
        .padding(.horizontal, 32)
        .padding(.top, 4)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Transições e ações

    private var stageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let insertionEdge: Edge = model.direction == .forward ? .trailing : .leading
        let removalEdge: Edge = model.direction == .forward ? .leading : .trailing
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: insertionEdge == .trailing ? 22 : -22)),
            removal: .opacity.combined(with: .offset(x: removalEdge == .leading ? -22 : 22))
        )
    }

    /// Troca de página com animação curta; devolve o resultado de `KeyPress` para as setas.
    @discardableResult
    private func go(_ change: () -> Bool) -> KeyPress.Result {
        let priorFocus = focusedControl
        var changed = false
        withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.28)) { changed = change() }
        if changed { focusBeforePageTurn = priorFocus }
        return changed ? .handled : .ignored
    }

    private func continueOrFinish() {
        var finished = false
        withAnimation(.smooth(duration: reduceMotion ? 0.15 : 0.28)) { finished = model.continueOrFinish() }
        if finished { onClose() }
    }

    private func skip() {
        model.skip()
        onClose()
    }
}

#if DEBUG
#Preview("Boas-vindas — Claro") {
    WelcomeSheet(defaults: UserDefaults(suiteName: "WelcomePreviewLight")!, onClose: {})
        .preferredColorScheme(.light)
}

#Preview("Boas-vindas — Escuro") {
    WelcomeSheet(defaults: UserDefaults(suiteName: "WelcomePreviewDark")!, onClose: {})
        .preferredColorScheme(.dark)
}
#endif
