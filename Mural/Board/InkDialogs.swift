import AppKit
import MuralKit
import SwiftUI

extension View {
    /// O que o menu Desenhar abre na janela (a confirmação de "Limpar Desenhos…") e as teclas das ferramentas com o mural em
    /// foco.
    func inkDialogs(_ session: BoardWindowSession) -> some View {
        modifier(InkDialogs(session: session))
    }
}

private struct InkDialogs: ViewModifier {
    let session: BoardWindowSession
    @AppStorage(InkToolbox.Key.letterShortcutsEnabled) private var letterShortcutsEnabled = true

    func body(content: Content) -> some View {
        @Bindable var ink = session.ink
        content
            // As mesmas teclas do menu Desenhar, pelo mural em foco: as duas vias chamam a mesma ação da sessão, então não importa
            // qual delas recebe a tecla primeiro. Num campo de texto nenhuma age, e quem digita recebe a letra (conferido em
            // `DrawingUITests.testToolKeysTypeIntoTextFields`).
            .onKeyPress(characters: Self.toolKeys, phases: .down) { press in
                guard letterShortcutsEnabled, press.modifiers.isEmpty, session.canDraw, let key = press.characters.first
                else { return .ignored }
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
            // Return conclui a forma nas alças; a curva, ele continua a partir da ponta (no teto de trechos, conclui). Sem forma a
            // tecla segue adiante (o botão padrão de uma folha, um campo de texto): por isso é uma tecla do mural, e não um item de
            // menu com Return puro, que a tiraria de todos.
            // Só o Return puro: com modificador (⌘↩, ⌥↩, ⇧↩) a tecla é de outro atalho e segue adiante.
            .onKeyPress(.return, phases: .down) { press in
                guard press.modifiers.isEmpty, session.ink.hasPendingShape else { return .ignored }
                // O trecho novo aparece (ou some a curva) sem nada falar disso: o VoiceOver avisa.
                switch session.continueOrCommitPendingShape() {
                case .continued:
                    let spoken =
                        session.ink.canContinuePendingCurve
                        ? InkWording.curveContinuedAnnouncement : InkWording.curveLastPieceAnnouncement
                    AccessibilityNotification.Announcement(spoken).post()
                case .committedWithoutRoom:
                    AccessibilityNotification.Announcement(InkWording.curveNoRoomAnnouncement).post()
                case .committed:
                    break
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
