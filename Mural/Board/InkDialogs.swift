import AppKit
import MuralKit
import SwiftUI

extension View {
    /// O que o menu Desenhar abre na janela (a folha de "Outra Cor…" e a confirmação de "Limpar Desenhos…") e as teclas das
    /// ferramentas com o mural em foco.
    func inkDialogs(_ session: BoardWindowSession) -> some View {
        modifier(InkDialogs(session: session))
    }
}

private struct InkDialogs: ViewModifier {
    let session: BoardWindowSession

    func body(content: Content) -> some View {
        @Bindable var ink = session.ink
        content
            // As mesmas teclas do menu Desenhar, pelo mural em foco: as duas vias chamam a mesma ação da sessão, então não importa
            // qual delas recebe a tecla primeiro. Num campo de texto nenhuma age, e quem digita recebe a letra (conferido em
            // `DrawingUITests.testToolKeysTypeIntoTextFields`).
            .onKeyPress(characters: Self.toolKeys, phases: .down) { press in
                guard press.modifiers.isEmpty, session.canDraw, let key = press.characters.first else { return .ignored }
                if key == InkWording.eraserKey {
                    session.selectEraser()
                } else if key == InkWording.connectKey {
                    session.selectConnectTool()
                } else if let tool = InkTool.allCases.first(where: { $0.shortcutKey == key }) {
                    session.selectInkTool(tool)
                } else if let shape = InkShapes.Kind.allCases.first(where: { $0.shortcutKey == key }) {
                    session.selectInkShape(shape)
                } else {
                    return .ignored
                }
                return .handled
            }
            // A permissão caiu, a sessão fechou ou o mural ficou só para ver com a ferramenta ligada: ela se desliga.
            .onChange(of: session.canDraw) { _, canDraw in
                if !canDraw { session.deactivateInkIfDrawingUnavailable() }
            }
            // O ponteiro muda de papel sem nada na tela dizer isso a quem não vê: o VoiceOver avisa.
            .onChange(of: session.ink.mode) { _, mode in
                AccessibilityNotification.Announcement(InkWording.announcement(for: mode)).post()
            }
            .sheet(isPresented: $ink.isPickingColor) {
                InkColorSheet(initial: session.ink.color) { session.ink.choose($0) }
            }
            .confirmationDialog("Limpar todos os desenhos deste mural?", isPresented: $ink.isConfirmingClear) {
                Button("Limpar Desenhos", role: .destructive) { session.clearInk() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Os traços saem do mural. Dá para trazê-los de volta com Editar › Desfazer.")
            }
    }

    private static let toolKeys = CharacterSet(
        charactersIn: String(
            InkTool.allCases.map(\.shortcutKey) + [InkWording.eraserKey, InkWording.connectKey]
                + InkShapes.Kind.allCases.map(\.shortcutKey)))
}

/// "Outra Cor…": o seletor de cores do sistema numa folha pequena. A cor só vale ao confirmar.
private struct InkColorSheet: View {
    let onChoose: (InkColor) -> Void

    @State private var color: Color
    @Environment(\.dismiss) private var dismiss

    init(initial: InkColor, onChoose: @escaping (InkColor) -> Void) {
        self.onChoose = onChoose
        _color = State(initialValue: InkStyle.color(initial))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Outra Cor")
                .font(.headline)
            ColorPicker("Cor do traço", selection: $color, supportsOpacity: false)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Usar Cor") {
                    if let chosen = InkColor(color) { onChoose(chosen) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 320)
        // O `ColorPicker` abre o painel de cores do sistema, que é uma janela à parte: sem isto ele continuaria aberto depois
        // de a folha fechar, mudando uma cor que ninguém mais usa.
        .onDisappear {
            if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.close() }
        }
    }
}
