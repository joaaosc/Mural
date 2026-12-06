import Foundation
import MuralKit

/// A pergunta ao fechar a janela do editor ou sair: título, explicação e o botão que confirma (o sistema põe Cancelar).
public nonisolated struct TextEditorCloseQuestion: Equatable, Sendable {
    public var title: String
    public var message: String?
    public var confirmTitle: String
    /// Confirmar apaga o documento (o editor do Buvard, que não guarda o texto).
    public var discardsText: Bool
    /// Calculado a cada uso (e não guardado): o texto sai no idioma do momento.
    public static var discard: TextEditorCloseQuestion {
        TextEditorCloseQuestion(
            title: String(
                localized: "Descartar o texto?", bundle: #bundle,
                comment: "Título da pergunta ao fechar o editor de texto: o texto atual será apagado."),
            message: nil,
            confirmTitle: String(
                localized: "Descartar", bundle: #bundle,
                comment: "Botão que confirma apagar o texto do editor ao fechar a janela."),
            discardsText: true)
    }
}

/// Os textos do editor de texto que dependem de números e de formatações. Funções puras, para testar sem tela.
public nonisolated enum TextEditorWording {
    /// "1 palavra", "12 palavras", "0 palavras" (o singular é a variação por plural da chave).
    public static func wordCount(_ count: Int) -> String {
        String(
            localized: "\(count) palavras", bundle: #bundle,
            comment: "Contagem de palavras do texto no rodapé do editor. O valor é a quantidade de palavras.")
    }

    /// "12 palavras · 64 caracteres", a contagem do rodapé do editor. O ponto médio só separa as duas medidas.
    public static func counts(_ counts: TextCounts) -> String {
        let characters = String(
            localized: "\(counts.characters) caracteres", bundle: #bundle,
            comment: "Contagem de caracteres do texto no rodapé do editor. O valor é a quantidade de caracteres.")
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
            String(
                localized: "\(count) imagens ficaram fora do rascunho guardado. Tire imagens do texto para guardar tudo.",
                bundle: #bundle,
                comment:
                    "Aviso do editor: o rascunho guardado não tem todas as imagens do texto. O valor é quantas ficaram de fora (variação por plural)."
            )
        case .notSaved:
            String(
                localized: "As últimas mudanças não foram guardadas no rascunho.", bundle: #bundle,
                comment: "Aviso do editor: a gravação automática do rascunho falhou.")
        }
    }

    /// A pergunta ao fechar quando o rascunho guardado não tem tudo; `nil` com tudo guardado.
    public static func closeQuestion(for result: EditorAutosave.SaveResult) -> TextEditorCloseQuestion? {
        switch result {
        case .saved: nil
        case .imagesLeftOut(let count):
            // Sem o número na frase, o singular e o plural são duas frases inteiras (o pronome concorda com "imagem").
            TextEditorCloseQuestion(
                title: String(
                    localized: "Fechar sem \(count) imagens?", bundle: #bundle,
                    comment:
                        "Título da pergunta ao fechar o editor quando imagens ficaram fora do rascunho. O valor é quantas (variação por plural)."
                ),
                message: count == 1
                    ? String(
                        localized:
                            "O rascunho guarda até \(TextEditorDraft.maximumImageCount) imagens e \(TextEditorDraft.maximumTotalImageBytes / 1_048_576) MB. Ao abrir de novo, o texto volta sem ela.",
                        bundle: #bundle,
                        comment:
                            "Explicação da pergunta ao fechar, no singular: 'ela' é a única imagem que ficou de fora. Os valores são o máximo de imagens e o tamanho máximo em MB."
                    )
                    : String(
                        localized:
                            "O rascunho guarda até \(TextEditorDraft.maximumImageCount) imagens e \(TextEditorDraft.maximumTotalImageBytes / 1_048_576) MB. Ao abrir de novo, o texto volta sem elas.",
                        bundle: #bundle,
                        comment:
                            "Explicação da pergunta ao fechar, no plural: 'elas' são as imagens que ficaram de fora. Os valores são o máximo de imagens e o tamanho máximo em MB."
                    ),
                confirmTitle: count == 1
                    ? String(
                        localized: "Fechar sem a imagem", bundle: #bundle,
                        comment: "Botão que confirma fechar o editor deixando uma imagem fora do rascunho.")
                    : String(
                        localized: "Fechar sem as imagens", bundle: #bundle,
                        comment: "Botão que confirma fechar o editor deixando várias imagens fora do rascunho."),
                discardsText: false)
        case .notSaved:
            TextEditorCloseQuestion(
                title: String(
                    localized: "Fechar sem guardar as últimas mudanças?", bundle: #bundle,
                    comment: "Título da pergunta ao fechar o editor quando o rascunho não pôde ser gravado."),
                message: String(
                    localized: "O rascunho não pôde ser gravado. Ao abrir de novo, volta o que estava guardado antes, se havia algo.",
                    bundle: #bundle, comment: "Explicação da pergunta ao fechar o editor quando o rascunho não pôde ser gravado."),
                confirmTitle: String(
                    localized: "Fechar sem guardar", bundle: #bundle,
                    comment: "Botão que confirma fechar o editor sem guardar as últimas mudanças."),
                discardsText: false)
        }
    }
}
