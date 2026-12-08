import Foundation

/// Regra do nome de um mural. O nome vira nome de arquivo (a cópia na pasta Buvard do iCloud Drive, o "Salvar uma Cópia…"), então
/// ele não aceita o que o macOS recusa num nome de arquivo: `/`, que separa pastas no disco, e `:`, que o Finder recusa por ser o
/// separador antigo do Mac. Quebras de linha e outros caracteres invisíveis de controle também ficam de fora.
public enum BoardName {
    /// Maior tamanho do nome, em bytes UTF-8: o macOS aceita 255 por componente, e sobra espaço para ".mural" e ".png".
    public static let maximumBytes = 200

    /// Nome usado quando o pedido fica vazio.
    public static var untitled: String {
        String(
            localized: "Mural sem título", bundle: #bundle,
            comment: "Nome padrão de um mural criado sem título. «mural» é o quadro de cartões do app.")
    }

    /// O que impede um nome de ser usado.
    public enum Issue: Equatable, Sendable {
        /// `:` ou `/`.
        case forbiddenCharacter(Character)
        /// Quebra de linha, tabulação ou outro caractere invisível de controle.
        case controlCharacter

        /// A frase mostrada embaixo do campo do nome.
        public var message: String {
            switch self {
            case .forbiddenCharacter(let character):
                String(
                    localized: "O nome do mural não pode ter “\(String(character))”, que o macOS não aceita em nomes de arquivo.",
                    bundle: #bundle,
                    comment:
                        "Aviso sob o campo do nome de um mural. O valor é o caractere proibido (: ou /). «mural» é o quadro de cartões do app."
                )
            case .controlCharacter:
                String(
                    localized: "O nome do mural não pode ter quebras de linha nem caracteres invisíveis.", bundle: #bundle,
                    comment: "Aviso sob o campo do nome de um mural. «mural» é o quadro de cartões do app.")
            }
        }
    }

    /// O primeiro problema do nome, na ordem do texto; `nil` se ele pode ser usado.
    public static func issue(in name: String) -> Issue? {
        for scalar in name.unicodeScalars {
            if scalar == ":" || scalar == "/" { return .forbiddenCharacter(Character(scalar)) }
            if scalar.properties.generalCategory == .control { return .controlCharacter }
        }
        return nil
    }

    /// O nome com `:` e `/` trocados por `-`, sem caracteres de controle, sem espaços nem ponto inicial, com no máximo `maximumBytes`;
    /// `fallback` (ou `untitled`) se nada sobrar. Serve para o nome que não passou por um campo, como o de um pacote importado ou o de um
    /// mural salvo antes desta regra.
    public static func sanitized(_ name: String, fallback: String? = nil) -> String {
        let scalars = name.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if scalar.properties.generalCategory == .control { return nil }
            return scalar == ":" || scalar == "/" ? "-" : scalar
        }
        var cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        // Um nome que começa com ponto viraria arquivo oculto no Finder.
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        // Corta por caractere (nunca no meio de um grafema) até caber no limite de bytes.
        while cleaned.utf8.count > maximumBytes { cleaned.removeLast() }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? (fallback ?? untitled) : cleaned
    }
}
