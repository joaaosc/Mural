import AppKit
import Foundation

/// Lê da área de transferência os links de apps da Apple (Atalhos, Mapas, Calendário, Tempo) que "Copiar Link" deixa nela.
///
/// Formatos aceitos: `WebURLsWithTitlesPboardType`, itens com `public.url` (com título em `public.url-name`) e texto com um
/// endereço por linha.
public enum AppLinkPasteboardReader {
    private static let urlsWithTitlesType = NSPasteboard.PasteboardType("WebURLsWithTitlesPboardType")
    private static let urlNameType = NSPasteboard.PasteboardType("public.url-name")

    /// Tipos que habilitam Colar para estes links.
    public static let pasteTypes: [NSPasteboard.PasteboardType] = [.URL, .string]

    /// Os links de app da área de transferência, sem repetir (`AppLinkSnapshot.dedupeKey`), na ordem da primeira ocorrência. Só
    /// devolve algo quando todo endereço achado é de app: com um link comum no meio, devolve vazio e o colar segue como link.
    /// Texto que não é só endereços (um parágrafo) é ignorado.
    public static func drafts(from pasteboard: NSPasteboard) -> [AppLinkDraft] {
        var candidates: [(url: URL, title: String?)] = []
        if let plist = pasteboard.propertyList(forType: urlsWithTitlesType) as? [Any], let addresses = plist.first as? [Any] {
            let titles = plist.count > 1 ? (plist[1] as? [Any] ?? []) : []
            for (index, address) in addresses.enumerated() {
                guard let url = (address as? String).flatMap(url(from:)) else { return [] }
                candidates.append((url, index < titles.count ? nonBlank(titles[index] as? String) : nil))
            }
        }
        for item in pasteboard.pasteboardItems ?? [] {
            guard let text = item.string(forType: .URL) else { continue }
            guard let url = url(from: text) else { return [] }
            candidates.append((url, nonBlank(item.string(forType: urlNameType))))
        }
        if let text = pasteboard.string(forType: .string), let urls = urls(inText: text) {
            candidates += urls.map { ($0, nil) }
        }

        var seen = Set<String>()
        var result: [AppLinkDraft] = []
        for candidate in candidates {
            guard let draft = AppLinkClassifier.classify(candidate.url, title: candidate.title) else { return [] }
            // O texto simples repete, sem o título, um endereço que já entrou com ele.
            if seen.contains(draft.snapshot.dedupeKey) { continue }
            // Sem título ao lado nem no endereço, o cartão se chamaria só "Livros"; como link comum, ele busca o título da página.
            if candidate.title == nil, AppLinkClassifier.isOpenLibraryBookURL(candidate.url),
                AppLinkClassifier.openLibraryTitle(in: candidate.url) == nil
            {
                return []
            }
            // O Notas não cria cartão (não há como confirmar que o link abre a nota): o endereço dele segue como link comum.
            if draft.app == .notes { continue }
            if seen.insert(draft.snapshot.dedupeKey).inserted { result.append(draft) }
        }
        return result
    }

    /// Os endereços de um texto em que toda linha não vazia é um endereço com esquema; `nil` quando alguma linha é texto comum.
    private static func urls(inText text: String) -> [URL]? {
        var result: [URL] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard let url = url(from: trimmed) else { return nil }
            result.append(url)
        }
        return result
    }

    /// Um endereço com esquema e sem espaços.
    private static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
            let url = URL(string: trimmed), url.scheme != nil
        else { return nil }
        return url
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
