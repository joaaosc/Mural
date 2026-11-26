import Foundation

/// As regras dos nomes de etiqueta de um cartão (`BoardItem.tags`). Ficam num lugar só porque o editor do cartão, a importação e
/// a cor de cada etiqueta (`LibraryOrganization.tagColors`) precisam concordar sobre o que é "a mesma etiqueta".
public enum TagName {
    /// Caracteres de uma etiqueta: o bastante para um nome, curto o bastante para caber numa linha do cartão.
    public static let maximumLength = 50
    /// Etiquetas por cartão: mais do que isso deixa de organizar e vira lista.
    public static let maximumCount = 20

    /// As etiquetas como o cartão as guarda: aparadas, com um espaço só entre as palavras, sem o `#` do começo (quem digita
    /// "#viagem" quer a etiqueta "viagem"), sem as vazias e cortadas em `maximumLength` caracteres. Das repetidas que só diferem
    /// em maiúsculas, acentos ou largura fica a primeira grafia, e das que passam de `maximumCount` ficam as primeiras.
    public static func normalize(_ tags: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for tag in tags {
            guard result.count < maximumCount else { break }
            let name = cleaned(tag)
            guard !name.isEmpty, seen.insert(key(name)).inserted else { continue }
            result.append(name)
        }
        return result
    }

    /// A chave que compara dois nomes já normalizados: "Viagem", "viagem" e "VIÁGEM" são a mesma etiqueta.
    public static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static func cleaned(_ tag: String) -> String {
        // Separar por `CharacterSet` (escalar a escalar): `Character.isWhitespace` olha só o primeiro escalar, e um acento solto depois de
        // uma quebra de linha grudava nela e sumia na segunda passada.
        let words = tag.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "#" }
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        // O corte pode cair logo depois de um espaço; aparar de novo evita duas grafias da mesma etiqueta.
        return String(words.joined(separator: " ").prefix(maximumLength)).trimmingCharacters(in: .whitespaces)
    }
}
