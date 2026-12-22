import Foundation

/// Os jeitos de guardar um texto colado.
public enum PasteKind: Hashable, Sendable {
    /// Nota.
    case text
    /// Um cartão de link para cada endereço do texto.
    case links(count: Int)

    /// O tipo de cartão que sai; `nil` para os links, que são vários cartões de tipos já conhecidos.
    public var itemKind: ItemKind? {
        switch self {
        case .text: .text
        case .links: nil
        }
    }
}

/// O que sugerir ao colar um texto: o jeito marcado de antemão, os jeitos oferecidos e os que não valem, com o motivo.
public struct PasteKindSuggestion: Equatable, Sendable {
    /// O jeito marcado de antemão; nunca um dos `unavailable`.
    public var suggested: PasteKind
    /// Os jeitos oferecidos, na ordem em que aparecem, os que não valem inclusive (para mostrar desligados). Vazio quando o texto
    /// está em branco.
    public var options: [PasteKind]
    /// Os jeitos de `options` que não valem para este texto, com o motivo em uma frase.
    public var unavailable: [PasteKind: String]

    public init(suggested: PasteKind, options: [PasteKind], unavailable: [PasteKind: String] = [:]) {
        self.suggested = suggested
        self.options = options
        self.unavailable = unavailable
    }
}

/// Uma nota preserva o texto e os anexos. Endereços puros também admitem cartões de link.
public enum PasteKindDetector {
    static var linksVeto: String {
        String(
            localized: "Cartões de link não guardam imagens nem cartões", bundle: #bundle,
            comment:
                "Dica de uma opção desligada ao colar: os cartões de link (um por endereço da web) não aceitam imagens nem cartões dentro deles."
        )
    }
    /// - Parameters:
    ///   - text: o texto colado.
    ///   - hasEmbeds: o texto tem cartões embutidos (`mural-card:`).
    ///   - hasImages: o texto tem imagens coladas.
    public static func detect(text: String, hasEmbeds: Bool, hasImages: Bool) -> PasteKindSuggestion {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return PasteKindSuggestion(suggested: .text, options: []) }

        let urls = WebLink.urls(inText: trimmed)
        guard !urls.isEmpty else { return PasteKindSuggestion(suggested: .text, options: [.text]) }
        let links = PasteKind.links(count: urls.count)
        return PasteKindSuggestion(
            suggested: .text, options: [.text, links], unavailable: hasEmbeds || hasImages ? [links: linksVeto] : [:])
    }
}
