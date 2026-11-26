import MuralKit

/// A pergunta ao fechar a janela do editor ou sair: título, explicação e o botão que confirma (o sistema põe Cancelar).
public nonisolated struct TextEditorCloseQuestion: Equatable, Sendable {
    public var title: String
    public var message: String?
    public var confirmTitle: String
    /// Confirmar apaga o documento (o editor do Buvard, que não guarda o texto).
    public var discardsText: Bool
    public static let discard = TextEditorCloseQuestion(
        title: "Descartar o texto?", message: nil, confirmTitle: "Descartar", discardsText: true)
}

/// Os textos do editor de texto que dependem de números e de formatações. Funções puras, para testar sem tela.
public nonisolated enum TextEditorWording {
    /// "1 palavra", "12 palavras", "0 palavras".
    public static func wordCount(_ count: Int) -> String {
        count == 1 ? "1 palavra" : "\(count) palavras"
    }

    /// "12 palavras · 64 caracteres", a contagem do rodapé do editor.
    public static func counts(_ counts: TextCounts) -> String {
        let characters = counts.characters == 1 ? "1 caractere" : "\(counts.characters) caracteres"
        return "\(wordCount(counts.words)) · \(characters)"
    }

    /// As transformações do texto que o editor oferece (menu Editar e "Transformar texto" na barra): todas as de `PasteTextFormat`,
    /// menos "como está" e as listas, que no editor são estilos do Markdown e alternam (`MarkdownCommand.list`).
    public static var formats: [PasteTextFormat] {
        PasteTextFormat.allCases.filter { ![.original, .bulletList, .taskList].contains($0) }
    }

    /// O atalho de menu da transformação, quando tem: ⌘⇧U maiúsculas, ⌘⇧K minúsculas.
    public static func shortcut(for format: PasteTextFormat) -> Character? {
        switch format {
        case .uppercase: "u"
        case .lowercase: "k"
        case .original, .tidy, .joinedLines, .bulletList, .taskList: nil
        }
    }

    /// O aviso junto à etiqueta do canto quando o rascunho guardado não tem tudo; `nil` com tudo guardado.
    public static func draftWarning(_ result: EditorAutosave.SaveResult) -> String? {
        switch result {
        case .saved: nil
        case .imagesLeftOut(let count):
            "\(count == 1 ? "1 imagem ficou" : "\(count) imagens ficaram") fora do rascunho guardado. Tire imagens do texto para guardar tudo."
        case .notSaved: "As últimas mudanças não foram guardadas no rascunho. Encurte o texto ou libere espaço no disco."
        }
    }

    /// A pergunta ao fechar quando o rascunho guardado não tem tudo; `nil` com tudo guardado.
    public static func closeQuestion(for result: EditorAutosave.SaveResult) -> TextEditorCloseQuestion? {
        switch result {
        case .saved: nil
        case .imagesLeftOut(let count):
            TextEditorCloseQuestion(
                title: count == 1 ? "Fechar sem 1 imagem?" : "Fechar sem \(count) imagens?",
                message:
                    "O rascunho guarda até \(TextEditorDraft.maximumImageCount) imagens e \(TextEditorDraft.maximumTotalImageBytes / 1_048_576) MB. Ao abrir de novo, o texto volta sem \(count == 1 ? "ela" : "elas").",
                confirmTitle: count == 1 ? "Fechar sem a imagem" : "Fechar sem as imagens", discardsText: false)
        case .notSaved:
            TextEditorCloseQuestion(
                title: "Fechar sem guardar as últimas mudanças?",
                message: "O rascunho não pôde ser gravado. Ao abrir de novo, volta a versão guardada antes.",
                confirmTitle: "Fechar sem guardar", discardsText: false)
        }
    }
}
