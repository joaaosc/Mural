import AppKit
import MuralKit

/// O que a pessoa digitou na folha de um app da Apple, avaliado para aquele app. Separado da view para ser testado.
enum AppLinkInput: Equatable {
    case empty
    /// Pronto para virar cartão.
    case ready(AppLinkDraft)
    /// É um link de outro app da Apple.
    case otherApp(AppLinkApp)
    /// Não é link de app e o app não aceita texto livre.
    case invalid

    /// Mapas e Tempo aceitam um endereço ou cidade escrito à mão: vira um link de busca sem coordenada, e o lugar é resolvido depois,
    /// no cartão.
    static func evaluate(_ text: String, for app: AppLinkApp) -> AppLinkInput {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil, let url = URL(string: trimmed), url.scheme != nil {
            if let draft = AppLinkClassifier.classify(url) { return draft.app == app ? .ready(draft) : .otherApp(draft.app) }
            // Texto com ":" sem esquema reconhecido ("Paris:França") é busca no Mapas e no Tempo; um endereço web não é.
            guard app == .maps || app == .weather, !["http", "https"].contains(url.scheme?.lowercased()) else { return .invalid }
        }
        var components: URLComponents?
        switch app {
        case .maps: components = URLComponents(string: "https://maps.apple.com/")
        case .weather: components = URLComponents(string: "weather://")
        default: break
        }
        let key = app == .maps ? "q" : "city"
        components?.queryItems = [URLQueryItem(name: key, value: trimmed)]
        guard let url = components?.url, let draft = AppLinkClassifier.classify(url), draft.app == app else { return .invalid }
        return .ready(draft)
    }

    var draft: AppLinkDraft? {
        if case .ready(let draft) = self { return draft }
        return nil
    }

    /// O link daquele app na área de transferência. Só por gesto da pessoa ("Colar link"): ler ao abrir a folha faria o macOS
    /// pedir permissão sem contexto.
    static func pasted(for app: AppLinkApp, from pasteboard: NSPasteboard = .general) -> AppLinkDraft? {
        var text = pasteboard.string(forType: .string) ?? ""
        if let draft = AppLinkPasteboardReader.drafts(from: pasteboard).first(where: { $0.app == app }) {
            text = draft.url.absoluteString
        }
        return evaluate(text, for: app).draft
    }
}

extension AppLinkApp {
    /// A instrução da folha de cada app.
    var sheetInstruction: String {
        switch self {
        case .notes: "Arraste a nota do Notas para o campo abaixo ou cole o link (Compartilhar › Copiar Link)."
        case .shortcuts: "No Atalhos, use Compartilhar › Copiar Link iCloud, ou cole shortcuts://…"
        case .maps: "No Mapas, use Compartilhar › Copiar Link, ou digite um endereço."
        case .weather: "No Tempo, use Compartilhar, ou digite a cidade."
        case .calendar: "Escolha o evento no seletor do Calendário."
        }
    }
}
