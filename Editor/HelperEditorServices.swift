import MuralEditorKit

/// Os serviços do Editor do Mural para o editor de texto: a tira dos cartões e as cores que o pacote desenha sozinho. Sem a busca
/// do Apple Music ("Música…" some do menu Inserir) e sem a folha de lembretes: a primeira exigiria o MusicKit ligado no portal para
/// o auxiliar, e a segunda pediria acesso ao app Lembretes. As duas ficam só no editor do próprio Mural. Um link do Apple Music
/// colado continua virando cartão, porque a leitura da área de transferência não depende do MusicKit.
final class HelperEditorServices: EditorServices {
    var appName: String { "Editor do Mural" }
}
