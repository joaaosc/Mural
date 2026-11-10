import Foundation

/// Monta os endereços `tel:`, `sms:` e `mailto:` dos contatos. Funções puras, para serem conferidas sem abrir nada.
///
/// O texto vem de um vCard de fora (colado, arrastado ou escolhido), então nada é montado por interpolação: o número só mantém o
/// que é discável, o endereço de e-mail só passa se tem a forma `nome@domínio` sem nenhum separador (`,` `;` `?` `&`…), e o
/// `URLComponents` escapa o que sobra. Assim um valor hostil nunca acrescenta destinatários, assunto ou outro esquema.
nonisolated enum ContactDialing {
    /// Caracteres que um número de telefone pode ter num `tel:`: dígitos ASCII, `+`, `*`, `#` e as pausas `,` e `;`.
    private static let dialable: Set<Character> = ["+", "*", "#", ",", ";"]

    /// Maior cadeia de discagem aceita: um número internacional com ramal e pausas cabe com folga; acima disso é lixo.
    static let maximumDialLength = 64
    /// Maior endereço de e-mail aceito (RFC 5321).
    static let maximumAddressLength = 254

    /// A cadeia de discagem de um telefone, mantendo só o que é discável e parando na primeira letra: "3333-4444 ramal 12"
    /// vira "33334444", para o ramal não ser discado como parte do número. `nil` se não sobra nada ou passa do teto.
    static func dialString(_ phone: String) -> String? {
        var result = ""
        for character in phone {
            if character.isLetter { break }
            if let ascii = character.asciiValue, (48...57).contains(ascii) || dialable.contains(character) {
                result.append(character)
            }
        }
        return result.isEmpty || result.count > maximumDialLength ? nil : result
    }

    /// O `tel:` do telefone, ou `nil` se não há o que discar.
    static func telURL(_ phone: String) -> URL? {
        dialString(phone).flatMap { url(scheme: "tel", path: $0) }
    }

    /// O `sms:` do telefone: só dígitos e o `+` do começo (pausas e `*#` não existem numa mensagem), ou `nil` se não sobra número.
    static func smsURL(_ phone: String) -> URL? {
        guard let dial = dialString(phone) else { return nil }
        let plus = dial.hasPrefix("+") ? "+" : ""
        let digits = dial.filter { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : url(scheme: "sms", path: plus + digits)
    }

    /// O `mailto:` do endereço, ou `nil` se ele não tem a forma `nome@domínio` ou traz espaço, vírgula, ponto e vírgula, `?`, `&`
    /// ou qualquer outro caractere que o `mailto:` trataria como separador.
    static func mailURL(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard trimmed.count <= maximumAddressLength, parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
            parts[0].allSatisfy(isLocalCharacter), parts[1].allSatisfy(isDomainCharacter),
            !parts[1].hasPrefix("."), !parts[1].hasSuffix(".")
        else { return nil }
        return url(scheme: "mailto", path: trimmed)
    }

    // MARK: Interno

    private static func isLocalCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "._+-'".contains(character)
    }

    private static func isDomainCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || ".-".contains(character)
    }

    private static func url(scheme: String, path: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.path = path
        return components.url
    }
}
