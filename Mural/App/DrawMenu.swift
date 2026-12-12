import MuralKit
import SwiftUI

/// O menu Desenhar: as ferramentas, com as teclas P, M, H e E (sem modificador), as formas (linha, seta, retângulo, elipse e
/// curva, teclas L, S, R, O e B) e Esc para desligar; a cor, a espessura e "Limpar Desenhos…", cada item com o seu símbolo.
/// Age na janela focada (`FocusedBoardActions`); fora do mural (pasta, página de cartão, mural só para ver) as ferramentas e
/// as formas ficam desabilitadas.
///
/// As teclas sem modificador não atrapalham quem digita, e isso é conferido por teste, não suposto: com a busca da barra lateral
/// ou o campo da legenda em foco, P, M, H e E chegam ao campo e nenhuma ferramenta liga; com uma folha aberta, Esc fecha a folha
/// e não desliga a ferramenta (`DrawingUITests`). A documentação do `keyboardShortcut(_:modifiers:)` diz que o atalho é
/// procurado na janela-chave, depois na janela principal e só então nos menus, o que explica o Esc (o Cancelar da folha está
/// na janela-chave); por que o campo de texto recebe a letra antes do menu não está documentado, e o teste é a garantia.
struct DrawMenuContent: View {
    let actions: FocusedBoardActions?
    @AppStorage(InkToolbox.Key.letterShortcutsEnabled, store: AppearancePreferences.appDefaults) private var letterShortcutsEnabled = true

    var body: some View {
        let ink = actions?.ink
        let canDraw = actions?.canDraw ?? false
        Section {
            ForEach(InkTool.allCases, id: \.self) { tool in
                Toggle(isOn: Binding(get: { ink?.tool == tool }, set: { _ in actions?.selectInkTool(tool) })) {
                    Label(tool.menuTitle, systemImage: tool.systemImage)
                }
                .keyboardShortcut(shortcut(for: tool.shortcutKey))
            }
            Toggle(isOn: Binding(get: { ink?.isErasing ?? false }, set: { _ in actions?.selectEraser() })) {
                Label(InkWording.eraser, systemImage: "eraser")
            }
            .keyboardShortcut(shortcut(for: InkWording.eraserKey))
        }
        .disabled(!canDraw)
        // As formas viram traços comuns, no estilo da última ferramenta: o apagador e o desfazer as tratam como um traço.
        Section("Formas") {
            ForEach(InkShapes.Kind.allCases) { shape in
                Toggle(isOn: Binding(get: { ink?.shape == shape }, set: { _ in actions?.selectInkShape(shape) })) {
                    Label(shape.menuTitle, systemImage: shape.systemImage)
                }
                .keyboardShortcut(shortcut(for: shape.shortcutKey))
                .help(shape.hint)
            }
        }
        .disabled(!canDraw)
        // Ligar Cartões não desenha tinta: a seta é uma ligação entre os dois cartões, que os acompanha quando eles se movem.
        Section {
            Toggle(isOn: Binding(get: { ink?.isConnecting ?? false }, set: { _ in actions?.selectConnectTool() })) {
                Label(InkWording.connect, systemImage: InkWording.connectSystemImage)
            }
            .keyboardShortcut(shortcut(for: InkWording.connectKey))
            .help(InkWording.connectHint)
        }
        .disabled(!canDraw)
        Button(InkWording.noTool, systemImage: "pointer.arrow") { actions?.deactivateInk() }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(!(ink?.isActive ?? false))
        Divider()
        Menu("Cor", systemImage: "paintpalette") {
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
        Menu("Espessura", systemImage: "lineweight") {
            ForEach(InkWidthLevel.allCases) { level in
                Toggle(
                    level.title,
                    isOn: Binding(get: { ink?.widthLevel == level }, set: { _ in actions?.setInkWidth(level) })
                )
            }
        }
        .disabled(ink == nil)
        Divider()
        Button("Limpar Desenhos…", systemImage: "trash") { actions?.requestClearInk() }
            .disabled(!(actions?.canClearInk ?? false))
    }

    private func shortcut(for key: Character) -> KeyboardShortcut? {
        letterShortcutsEnabled ? KeyboardShortcut(KeyEquivalent(key), modifiers: []) : nil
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
