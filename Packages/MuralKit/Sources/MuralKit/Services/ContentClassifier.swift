import Foundation
import StretchText
import UniformTypeIdentifiers

/// Decide que tipo de cartão um arquivo ou texto deve virar.
public enum ContentClassifier {
    /// Tamanho máximo de texto que ainda vira post-it.
    public static let stickyLimit = 140

    /// O ponto único que liga o EPUB ao cartão de livro: o `.epub` vem como `.book` de `kind(for:)` e de `kind(forFileAt:)`, e
    /// `ItemImporter` o importa como livro (inclusive a pasta `.epub` do app Livros), lido no leitor da página do cartão.
    static let classifiesEpubAsBook = true

    /// Classifica um arquivo pelo tipo uniforme (UTType) da extensão.
    public static func kind(forFileAt url: URL) -> ItemKind? {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        return kind(for: type)
    }

    /// Classifies a file using an explicit uniform type. This is the preferred
    /// path for providers such as PhotosPicker, whose temporary file name is
    /// not a reliable source of content type information.
    public static func kind(for type: UTType) -> ItemKind? {
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        // Depois do vídeo: `public.movie` não inclui áudio puro (m4a, mp3, wav), que vira cartão de áudio.
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .pdf) { return .pdf }
        if classifiesEpubAsBook, type.conforms(to: .epub) { return .book }
        if type.conforms(to: .plainText) { return .text }
        return nil
    }

    /// Returns a safe extension for a supported type. The provider's original
    /// filename is used only as a fallback when the type has no preferred one.
    public static func preferredFileExtension(for type: UTType) -> String? {
        guard kind(for: type) != nil else { return nil }
        return type.preferredFilenameExtension
    }

    /// Classifica texto colado: lista, post-it ou nota. Uma lista numerada (`1. `, `2) `) ou com `+ `, `◦ ` e `▪ ` também
    /// vale como lista (`ChecklistParser.looksLikeChecklist`), no ⌘V como no painel.
    public static func kind(forText text: String) -> ItemKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if ChecklistParser.looksLikeChecklist(trimmed) { return .checklist }
        if trimmed.count <= stickyLimit { return .sticky }
        return .text
    }

    /// Opções do popup de colar: a sugestão é a mesma classificação de `kind(forText:)`.
    public static func pasteChoice(forText text: String) -> PasteChoice {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return PasteChoice(suggested: kind(forText: trimmed), offersChecklist: ChecklistParser.looksLikeChecklist(trimmed))
    }

    /// Nome padrão de uma nota sem nenhuma linha de texto no idioma atual.
    public static var defaultNoteTitle: String {
        String(localized: "Nota", bundle: #bundle, comment: "Título padrão de uma nota sem texto na primeira linha.")
    }

    /// Todos os títulos automáticos conhecidos para uma nota sem texto nos cinco idiomas do app (além do idioma atual), para que
    /// uma nota gravada num idioma continue sendo reconhecida como sem título próprio quando aberta ou exportada em outro.
    public static var defaultNoteTitles: Set<String> {
        [defaultNoteTitle, "Nota", "Note", "Notiz"]
    }

    /// Primeira linha de texto (fora linhas de imagem e marcador provisório), encurtada; `nil` quando o corpo não tem texto.
    public static func derivedTitle(forText text: String, limit: Int = 48) -> String? {
        guard
            let first = text.split(whereSeparator: \.isNewline)
                .first(where: { MarkdownImage.parse($0) == nil && !NoteImageMarkup.isPendingLine($0) })
                .map(String.init)
        else { return nil }
        let clean = first.trimmingCharacters(in: CharacterSet(charactersIn: "#-*• ").union(.whitespaces))
        guard !clean.isEmpty else { return nil }
        if clean.count <= limit { return clean }
        return String(clean.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Verdadeiro quando a pessoa escolheu explicitamente um título que coincide com o nome automático de uma nota sem texto
    /// ("Nota", "Note", "Notiz"): gravar `titleSetByUser` nesse caso evita que a exportação confunda o título com o recuo automático.
    public static func shouldMarkExplicitNoteTitle(cleanTitle: String, body: String?) -> Bool {
        !cleanTitle.isEmpty && derivedTitle(forText: body ?? "") == nil && defaultNoteTitles.contains(cleanTitle)
    }

    /// Título sugerido para um texto: a primeira linha, encurtada, ou o nome padrão de nota quando não há texto.
    public static func title(forText text: String, limit: Int = 48) -> String {
        derivedTitle(forText: text, limit: limit) ?? defaultNoteTitle
    }
}
