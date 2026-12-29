import SwiftUI

/// Chave da preferência que mostra ou esconde o botão de ajuda na barra da janela (ligada por padrão).
enum TutorialPreference {
    static let showsButtonKey = "showsTutorialButton"

    /// O botão de ajuda à mostra na barra (ligado até a pessoa desligar nos Ajustes).
    static func showsButton(in defaults: UserDefaults = AppearancePreferences.appDefaults) -> Bool {
        // `bool(forKey:)` também entende o texto "NO" de um argumento de lançamento (`-showsTutorialButton NO`), que `as? Bool` ignora.
        defaults.object(forKey: showsButtonKey) == nil ? true : defaults.bool(forKey: showsButtonKey)
    }
}

/// Uma página do tutorial rápido de referência.
struct TutorialPage: Equatable {
    let symbol: String
    let title: String
    let text: String

    static let all: [TutorialPage] = [
        TutorialPage(
            symbol: "square.grid.2x2", title: String(localized: "Crie e abra murais", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Use o botão + ou ⌘N para criar um mural. Os que você já tem ficam na barra lateral, e cada um aberto vira uma aba.",
                comment: "Instrução completa sobre criar e abrir murais")),
        TutorialPage(
            symbol: "list.clipboard", title: String(localized: "Cole e arraste", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Cole com ⌘V textos, imagens e links, ou arraste arquivos do Finder para o mural. Cada um vira um cartão que você move como quiser.",
                comment: "Instrução completa sobre colar e arrastar conteúdo")),
        TutorialPage(
            symbol: "folder", title: String(localized: "Pastas e prévia", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Solte um cartão sobre uma pasta para guardá-lo nela. Passe o ponteiro sobre a pasta para espiar o que há dentro, sem abri-la.",
                comment: "Instrução completa sobre pastas e prévia")),
        TutorialPage(
            symbol: "pencil.tip", title: String(localized: "Desenhar", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Escolha a ferramenta na aba Desenhar da barra lateral ou pelas teclas. Depois, mantenha o botão do mouse (ou do trackpad) pressionado e arraste no mural; clicar na ferramenta não desenha nada sozinho. Solte para terminar, Esc sai da ferramenta e ⌘Z desfaz.",
                comment: "Instrução completa sobre desenhar no mural")),
        TutorialPage(
            symbol: "rectangle.on.rectangle",
            title: String(localized: "Painel da barra de menus", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "O ícone na barra de menus abre o painel com todos os murais. Ele também abre pelo atalho global, pelo botão da janela e pelo menu Janela.",
                comment: "Instrução completa sobre abrir o painel da barra de menus")),
        TutorialPage(
            symbol: "text.document", title: String(localized: "Editor de texto", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Abra o editor pelo menu Janela ou pelo painel para escrever com calma. Depois, \"Colar no Mural\" leva o texto para o mural que você escolher.",
                comment: "Instrução completa sobre o editor de texto")),
        TutorialPage(
            symbol: "square.and.arrow.up", title: String(localized: "Compartilhar cópias", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Use Arquivo › Salvar uma Cópia… para criar um arquivo .buvard. Abra a cópia em outro Mac com o Buvard. As alterações ficam em cada Mac.",
                comment: "Instrução completa sobre o envio de cópias")),
    ]
}

/// A folha do tutorial rápido: sete páginas curtas com controles em Liquid Glass, setas de teclado e indicador expansível.
struct TutorialView: View {
    let onClose: () -> Void

    @State private var index = 0
    @State private var direction: Direction = .forward
    @State private var hasSettledInitialFocus = false
    /// Foco capturado antes da troca de página, pois desabilitar o botão na borda pode limpar `@FocusState` antes da tarefa rodar.
    @State private var focusBeforePageTurn: Control?
    @AppStorage(TutorialPreference.showsButtonKey) private var showsButton = true
    /// O sistema põe o foco do teclado no primeiro controle da folha ("Não mostrar o botão de ajuda"), e no macOS 27 o foco de um botão
    /// de link é um retângulo azul-claro em volta dele (medido em 09/11). O foco nasce no botão de avançar e só se move quando o
    /// botão focado fica desabilitado (Avançar na última página ou Anterior na primeira); o link continua ao alcance do Tab.
    @FocusState private var focusedControl: Control?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    enum Direction: Equatable {
        case forward, backward
    }

    enum Control: Hashable {
        case previous, next, close
    }

    /// Decide se o foco precisa ser transferido após a mudança de página (evita foco preso em botão desabilitado sem roubar foco).
    static func targetFocusAfterPageChange(
        current: Control?, pageIndex: Int, pageCount: Int
    ) -> Control? {
        if pageIndex == pageCount - 1, current == .next {
            return .close
        }
        if pageIndex == 0, current == .previous {
            return .next
        }
        return current
    }

    private let pages = TutorialPage.all

    var body: some View {
        let page = pages[index]
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(.tint.opacity(0.12))
                    .frame(width: 84, height: 84)
                    .overlay {
                        Circle()
                            .strokeBorder(.tint.opacity(0.22), lineWidth: 1)
                    }
                Image(systemName: page.symbol)
                    .font(.system(size: 38, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
            }
            .accessibilityHidden(true)
            .id(index)
            .transition(reduceMotion ? .opacity : .push(from: direction == .forward ? .trailing : .leading))

            VStack(spacing: 8) {
                Text(page.title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text(page.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .top)

            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { dot in
                    let isActive = dot == index
                    Capsule(style: .continuous)
                        .fill(
                            isActive
                                ? AnyShapeStyle(.tint)
                                : AnyShapeStyle(Color.primary.opacity(contrast == .increased ? 0.42 : 0.22))
                        )
                        .frame(width: isActive ? 20 : 7, height: 7)
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                        .onTapGesture { go(to: dot) }
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: index)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Página \(index + 1) de \(pages.count)")
            .accessibilityIdentifier("tutorial-page-dots")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: go(to: min(index + 1, pages.count - 1))
                case .decrement: go(to: max(index - 1, 0))
                @unknown default: break
                }
            }

            HStack(spacing: 8) {
                Button("Não mostrar o botão de ajuda") {
                    showsButton = false
                    onClose()
                }
                .buttonStyle(.link)
                .font(.callout)
                .accessibilityIdentifier("tutorial-hide-button")
                Spacer()
                Button("Página anterior", systemImage: "chevron.left") { go(to: index - 1) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(index == 0)
                    .focused($focusedControl, equals: .previous)
                    .accessibilityIdentifier("tutorial-previous")
                Button("Próxima página", systemImage: "chevron.right") { go(to: index + 1) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(index == pages.count - 1)
                    .focused($focusedControl, equals: .next)
                    .accessibilityIdentifier("tutorial-next")
                Button("Fechar", action: onClose)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.cancelAction)
                    .focused($focusedControl, equals: .close)
                    .accessibilityIdentifier("tutorial-close")
            }
        }
        .defaultFocus($focusedControl, .next)
        // Vincula a transferência de foco ao ciclo de vida da página atual: não rouba o foco do botão "Anterior" em páginas
        // intermediárias e transfere apenas quando o controle focado fica desabilitado (ou na abertura inicial).
        .task(id: index) {
            if !hasSettledInitialFocus {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard !Task.isCancelled else { return }
                hasSettledInitialFocus = true
                if focusedControl == nil {
                    focusedControl = index == pages.count - 1 ? .close : .next
                }
            } else {
                let priorFocus = focusBeforePageTurn ?? focusedControl
                focusBeforePageTurn = nil
                await Task.yield()
                guard !Task.isCancelled else { return }
                let target = Self.targetFocusAfterPageChange(
                    current: priorFocus, pageIndex: index, pageCount: pages.count)
                if target != priorFocus, target != focusedControl {
                    focusedControl = target
                }
            }
        }
        .onChange(of: index) { _, newIndex in
            AccessibilityNotification.Announcement(
                String(
                    localized: "Página \(newIndex + 1) de \(pages.count): \(pages[newIndex].title)",
                    comment: "Aviso falado ao trocar de página nas boas-vindas; inclui número, total e título da página."
                )
            ).post()
        }
        .onKeyPress(.leftArrow) {
            guard index > 0 else { return .ignored }
            go(to: index - 1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard index < pages.count - 1 else { return .ignored }
            go(to: index + 1)
            return .handled
        }
        .padding(28)
        .frame(width: 460)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorial-sheet")
    }

    private func go(to newIndex: Int) {
        guard pages.indices.contains(newIndex), newIndex != index else { return }
        focusBeforePageTurn = focusedControl
        direction = newIndex > index ? .forward : .backward
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { index = newIndex }
    }
}

#if DEBUG
#Preview("Tutorial — Claro") {
    TutorialView(onClose: {})
        .preferredColorScheme(.light)
}

#Preview("Tutorial — Escuro") {
    TutorialView(onClose: {})
        .preferredColorScheme(.dark)
}
#endif
