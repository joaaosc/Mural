import AppKit
import MuralKit
import SwiftUI

/// O popover do tema do mural da aba ativa, aberto pelo botão Tema da barra da janela (`WindowToolbar`). Duas seções com
/// título: a aparência do app (Automática, Clara, Escura, que vale para todos os murais) e o tema deste mural, guardado no
/// estado de visualização dele. No rodapé, "Usar o padrão do app" tira o tema próprio (o padrão em si muda nos Ajustes).
///
/// A aparência e o rodapé ficam fixos; só a seção do tema rola, e só quando o popover não cabe entre a barra da janela e a
/// borda de baixo da tela (editor do tema próprio aberto numa tela baixa).
struct ThemePopover: View {
    let session: BoardWindowSession
    let store: ThemeStore
    let dismiss: () -> Void

    /// O foco das amostras do seletor mora aqui para o foco inicial do popover inteiro nascer no tema em uso, e não no
    /// primeiro controle (o seletor de aparência abria com o anel do teclado em volta do segmento escolhido).
    @FocusState private var focusedPalette: ThemePalette?
    @State private var scroll = ScrollPosition()

    /// Largura fixa: cabem cinco amostras por fileira, e o popover não muda de largura quando o editor abre.
    private static let width: CGFloat = 360

    private var boardPalette: ThemePalette? { session.themePalette.flatMap(ThemePalette.init(rawValue:)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            appearance
                .padding()
            Divider()
            ScrollView {
                theme
                    .padding()
                    // Abrir o editor do tema próprio aumenta a seção: se ela passar a rolar, o editor vem para a vista.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: { old, new in
                        if old > 0, new > old { scroll.scrollTo(edge: .bottom) }
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($scroll)
            // Com o tema próprio em uso, o que interessa ver primeiro é a linha dele e o editor, no fim da seção.
            .defaultScrollAnchor(boardPalette == .custom ? .bottom : .top)
            // Altura rígida: a do conteúdo, até o teto. Com altura flexível o popover não acompanharia o editor abrindo
            // (ele só segue o tamanho que o conteúdo exige), e a seção rolaria dentro da altura com que nasceu.
            .frame(maxHeight: maximumThemeHeight)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            footer
                .padding()
        }
        .frame(minWidth: Self.width)
        .defaultFocus($focusedPalette, boardPalette ?? store.defaultPalette)
        // Com o popover ainda entrando o pedido de foco não pega, e o sistema o deixa no primeiro controle: pede de novo
        // quando ele assenta. Com a navegação por teclado do macOS desligada as amostras não recebem foco, e nada muda.
        .task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard !Task.isCancelled else { return }
            focusedPalette = boardPalette ?? store.defaultPalette
        }
    }

    /// Claro ou escuro vale para o app inteiro (não só para este mural), como nos Ajustes: por isso a seção diz "do app".
    private var appearance: some View {
        VStack(alignment: .leading) {
            Text("Aparência do app")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            AppAppearancePicker(identifier: "theme-appearance")
                .labelsHidden()
        }
    }

    private var theme: some View {
        VStack(alignment: .leading) {
            // Um elemento só para o VoiceOver: o título da seção e o tema que está valendo.
            HStack(alignment: .firstTextBaseline) {
                Text("Tema deste mural")
                    .font(.headline)
                Spacer()
                Text(currentThemeName)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tema deste mural: \(currentThemeName)")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("theme-current")
            ThemePalettePicker(
                optionalSelection: Binding(
                    get: { boardPalette },
                    // Escolher a paleta que já vale por padrão também grava: o mural passa a ter tema próprio.
                    set: { if let palette = $0 { session.setThemePalette(palette.rawValue) } }
                ),
                identifierPrefix: "theme", isCompact: true, focus: $focusedPalette)
        }
    }

    /// Sempre à vista, fora da rolagem: é a saída do tema próprio, e o título da seção já diz qual tema vale agora.
    private var footer: some View {
        Button("Usar o padrão do app") {
            session.setThemePalette(nil)
            dismiss()
        }
        .disabled(session.themePalette == nil)
        .help("Tira o tema próprio deste mural: ele volta a seguir o tema padrão, escolhido nos Ajustes")
        .accessibilityIdentifier("theme-use-default")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// O tema que vale neste mural: o dele, ou o padrão do app com o nome entre parênteses.
    private var currentThemeName: String {
        boardPalette?.title
            ?? String(
                localized: "Padrão do app (\(store.defaultPalette.title))",
                comment: "Nome do tema padrão do app com o nome da paleta atual")
    }

    /// O teto da altura da seção que rola: o popover nasce sob a barra da janela e o sistema não o encolhe; mais alto que o
    /// espaço até a borda de baixo da tela, o rodapé ficava cortado. A folga cobre a barra da janela (cerca de 52 pt), a
    /// seta e a margem do popover (44) e as partes fixas dele, a aparência e o rodapé (140). Sem janela para medir (não
    /// deveria acontecer), vale uma altura que cabe em qualquer tela.
    private var maximumThemeHeight: CGFloat {
        guard let window = NSApp.mainWindow, let screen = window.screen else { return 420 }
        return max(180, window.frame.maxY - screen.visibleFrame.minY - 236)
    }
}
