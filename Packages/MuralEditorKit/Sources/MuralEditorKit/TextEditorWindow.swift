/// A cena do editor de texto: uma janela com os controles padrão. No Mural, aberta pelo menu, pelo painel da barra de menus e por
/// `TextEditorOpener`; no Editor do Buvard, é a janela do app.
public enum TextEditorWindow {
    /// O identificador da cena (`Window(_, id:)`), usado para abri-la.
    public static let sceneID = "text-editor"
    /// O identificador de acessibilidade da janela, para os testes de interface.
    public static let accessibilityIdentifier = "text-editor-window"
}
