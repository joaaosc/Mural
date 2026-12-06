import Foundation
import MuralEditorKit

/// Os serviços do Editor do Buvard para o editor de texto: a tira dos cartões e as cores que o pacote desenha sozinho, e a busca do
/// Apple Music direto pelo MusicKit (com rede). Sem a folha de lembretes, que pediria acesso ao app Lembretes: "Lembrete…" fica só
/// no editor do próprio Mural.
final class HelperEditorServices: EditorServices {
    private let catalog = MusicKitCatalog()

    var appName: String {
        String(
            localized: "Editor do Buvard",
            comment: "Nome do app auxiliar de escrita que vem dentro do Buvard, dito nas frases do editor. Mantenha 'Buvard'.")
    }

    var musicCatalog: (any EditorMusicCatalog)? { catalog }
}
