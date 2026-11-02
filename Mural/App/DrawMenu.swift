import MuralKit
import SwiftUI

/// O menu Desenhar: as ferramentas, com as teclas P, M, H e E (sem modificador) e Esc para desligar; a cor, a espessura e
/// "Limpar Desenhos…". Age na janela focada (`FocusedBoardActions`); fora do mural (pasta, página de cartão, mural só para ver)
/// as ferramentas ficam desabilitadas.
///
/// As teclas sem modificador não atrapalham quem digita: o macOS entrega a tecla primeiro ao campo de texto em foco, e o menu
/// só a recebe quando ninguém a usou.
struct DrawMenuContent: View {
    let actions: FocusedBoardActions?

    var body: some View {
        let ink = actions?.ink
        let canDraw = actions?.canDraw ?? false
        Section {
            ForEach(InkTool.allCases, id: \.self) { tool in
                Toggle(
                    tool.menuTitle,
                    isOn: Binding(get: { ink?.tool == tool }, set: { _ in actions?.selectInkTool(tool) })
                )
                .keyboardShortcut(KeyEquivalent(tool.shortcutKey), modifiers: [])
            }
            Toggle("Apagador", isOn: Binding(get: { ink?.isErasing ?? false }, set: { _ in actions?.selectEraser() }))
                .keyboardShortcut("e", modifiers: [])
        }
        .disabled(!canDraw)
        Button("Nenhuma Ferramenta") { actions?.deactivateInk() }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(!(ink?.isActive ?? false))
        Divider()
        Menu("Cor") {
            ForEach(InkPalette.swatches) { swatch in
                colorToggle(swatch.name, swatch.color, current: ink?.color)
            }
            if let recents = ink?.recentColors, !recents.isEmpty {
                Section("Recentes") {
                    ForEach(recents, id: \.self) { color in
                        colorToggle(color.displayHex, color, current: ink?.color)
                    }
                }
            }
            Divider()
            Button("Outra Cor…") { actions?.requestCustomInkColor() }
        }
        .disabled(ink == nil)
        Menu("Espessura") {
            ForEach(InkWidthLevel.allCases) { level in
                Toggle(
                    level.title,
                    isOn: Binding(get: { ink?.widthLevel == level }, set: { _ in actions?.setInkWidth(level) })
                )
            }
        }
        .disabled(ink == nil)
        Divider()
        Button("Limpar Desenhos…") { actions?.requestClearInk() }
            .disabled(!(actions?.canClearInk ?? false))
    }

    private func colorToggle(_ name: String, _ color: InkColor, current: InkColor?) -> some View {
        Toggle(isOn: Binding(get: { current == color }, set: { _ in actions?.chooseInkColor(color) })) {
            Label {
                Text(name)
            } icon: {
                Image(nsImage: InkPalette.swatchImage(for: color))
            }
        }
        .labelStyle(.titleAndIcon)
    }
}
