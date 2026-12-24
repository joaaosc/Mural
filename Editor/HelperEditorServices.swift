import Foundation
import MuralEditorKit

/// Os serviços do Editor do Buvard para o editor de texto: a tira dos cartões e as cores que o pacote desenha sozinho.
/// Sem MusicKit nem EventKit/Lembretes (que pertencem exclusivamente ao app principal com player e gerenciamento).
final class HelperEditorServices: EditorServices {
    var appName: String {
        String(
            localized: "Editor do Buvard",
            comment: "Nome do app auxiliar de escrita que vem dentro do Buvard, dito nas frases do editor. Mantenha 'Buvard'.")
    }
}
