import Observation

/// O estado do editor de texto que vale para o app inteiro: o documento, se a janela está aberta e o que fazer ao pedir para colar
/// no mural.
///
/// Um só por app (`shared`): reabrir a janela mostra o mesmo texto até ela ser fechada. O texto só vai para o disco se o app o guarda
/// por conta própria (`EditorAutosave`, no Editor do Buvard; ele liga `keepsTextOnClose`).
///
/// Contrato de quem fecha ou usa o editor:
/// - Fechar a janela com texto pede confirmação (`dismissalConfirmationDialog`, que também aparece no fechamento por código, e
///   sair do app também pergunta, `shouldAskBeforeQuit`), a menos que o app guarde o texto sozinho (`keepsTextOnClose`). Quem
///   fechar a janela por código precisa limpar o documento antes (`document.clear()`), ou a pergunta aparece.
/// - Depois de colar no mural com sucesso, o editor continua aberto com o texto (decisão de uso): quem cola não limpa nem fecha.
/// - "Colar no mural…" só vale com `onPasteRequested` ligado, para o botão nunca ficar sem efeito.
@MainActor @Observable
public final class TextEditorSession {
    /// O editor do app.
    public static let shared = TextEditorSession()

    /// O documento. Um só por vez.
    public let document = TextEditorDocument()

    /// A janela do editor está aberta.
    public var isOpen = false

    /// O app guarda o texto em disco sozinho (`EditorAutosave`): fechar a janela ou sair não o perde, e por isso não pergunta antes.
    /// Só o Editor do Buvard liga; o editor do próprio Mural não guarda o texto entre aberturas e continua perguntando.
    public var keepsTextOnClose = false

    /// Chamado por "Colar no mural…" (⌘↩). Quem escolhe o mural é a galeria de destinos, ligada aqui depois; sem ele, colar fica
    /// desabilitado.
    @ObservationIgnored public var onPasteRequested: (@MainActor () -> Void)?

    /// Abre a janela do editor (ou a traz para a frente). Ligado pelo app, que sabe abrir a cena.
    @ObservationIgnored public var openWindow: (@MainActor () -> Void)?

    /// O rascunho automático do app, quando ele guarda o texto (`keepsTextOnClose`); o app liga. `lastSave` é observado pelo próprio
    /// `EditorAutosave`.
    @ObservationIgnored public var autosave: EditorAutosave?

    public init() {}

    /// A pergunta ao fechar a janela: descartar, num app que não guarda o texto; fechar sem o que ficou fora do rascunho, num app
    /// que guarda; nenhuma com o documento vazio ou tudo guardado.
    public var closeQuestion: TextEditorCloseQuestion? {
        guard !document.isEmpty else { return nil }
        guard keepsTextOnClose else { return .discard }
        return autosave.flatMap { TextEditorWording.closeQuestion(for: $0.lastSave) }
    }

    /// Há texto a perder: fechar a janela ou sair do app pergunta antes. Nunca, se o app guarda o texto sozinho (`keepsTextOnClose`).
    public var shouldAskBeforeQuit: Bool {
        !keepsTextOnClose && !document.isEmpty
    }

    /// Dá para pedir "Colar no mural…": há texto e alguém para receber o pedido.
    public var canRequestPaste: Bool {
        !document.isEmpty && onPasteRequested != nil
    }

    /// Abre o editor em branco, como o painel da barra de menus pede: se a janela está fechada, o documento começa vazio; se ela já
    /// está aberta com texto, o texto é da pessoa e fica (a janela só volta para a frente).
    public func openBlank() {
        if !isOpen { document.clear() }
        openWindow?()
    }
}
