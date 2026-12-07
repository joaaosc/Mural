import SwiftUI

/// Chave da preferência que mostra ou esconde o botão de ajuda na barra da janela (ligada por padrão).
enum TutorialPreference {
    static let showsButtonKey = "showsTutorialButton"

    /// O botão de ajuda à mostra na barra (ligado até a pessoa desligar nos Ajustes).
    static func showsButton(in defaults: UserDefaults = .standard) -> Bool {
        // `bool(forKey:)` também entende o texto "NO" de um argumento de lançamento (`-showsTutorialButton NO`), que `as? Bool` ignora.
        defaults.object(forKey: showsButtonKey) == nil ? true : defaults.bool(forKey: showsButtonKey)
    }
}

/// Uma página do tutorial.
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
            symbol: "icloud", title: String(localized: "iCloud e compartilhar", comment: "Título de uma página da ajuda"),
            text: String(
                localized:
                    "Guarde murais no iCloud para vê-los em outros Macs e convide pessoas pelo botão Compartilhar. Para enviar uma imagem ou uma cópia, use \"Compartilhar ou exportar\".",
                comment: "Instrução completa sobre iCloud e compartilhamento")),
    ]
}

/// A folha do tutorial: sete páginas curtas, com setas e pontos de página.
struct TutorialView: View {
    let onClose: () -> Void

    @State private var index = 0
    @AppStorage(TutorialPreference.showsButtonKey) private var showsButton = true
    /// O sistema põe o foco do teclado no primeiro controle da folha ("Não mostrar o botão de ajuda"), e no macOS 27 o foco de um botão
    /// de link é um retângulo azul-claro em volta dele (medido em 09/11). O foco nasce no botão de avançar; o link continua ao
    /// alcance do Tab.
    @FocusState private var isNextFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pages = TutorialPage.all

    var body: some View {
        let page = pages[index]
        VStack(spacing: 20) {
            Image(systemName: page.symbol)
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(.tint)
                .frame(height: 72)
                .accessibilityHidden(true)
                .id(index)
                .transition(reduceMotion ? .opacity : .push(from: .trailing))
            VStack(spacing: 8) {
                Text(page.title).font(.title2.weight(.semibold))
                Text(page.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .top)

            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { dot in
                    Circle()
                        .fill(dot == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                String(localized: "Página \(index + 1) de \(pages.count)", comment: "Página atual e número total de páginas da ajuda")
            )
            .accessibilityIdentifier("tutorial-page-dots")

            HStack {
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
                    .disabled(index == 0)
                    .accessibilityIdentifier("tutorial-previous")
                Button("Próxima página", systemImage: "chevron.right") { go(to: index + 1) }
                    .labelStyle(.iconOnly)
                    .disabled(index == pages.count - 1)
                    .focused($isNextFocused)
                    .accessibilityIdentifier("tutorial-next")
                Button("Fechar", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("tutorial-close")
            }
        }
        .defaultFocus($isNextFocused, true)
        // Com a folha ainda entrando, o foco padrão não pega e cai no primeiro controle (o link): pede de novo depois que ela
        // assenta, como no campo de busca da barra lateral.
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isNextFocused = true
        }
        .padding(28)
        .frame(width: 440)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tutorial-sheet")
    }

    private func go(to newIndex: Int) {
        guard pages.indices.contains(newIndex) else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { index = newIndex }
    }
}

#Preview("Tutorial") {
    TutorialView(onClose: {})
}
