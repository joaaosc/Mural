import Foundation

/// O texto extraído de um documento (PDF ou EPUB), em pedaços: uma página de PDF ou um capítulo de EPUB por pedaço. Fica em
/// pedaços para o resultado da busca poder dizer ONDE o termo apareceu ("página 12", "capítulo Três").
///
/// É o que o cache em disco guarda (`Codable`), então só ganha campos com cuidado: mudar a forma pede subir
/// `DocumentTextCache.formatVersion`.
public struct DocumentText: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case pdf, epub
    }

    public struct Segment: Codable, Equatable, Sendable {
        /// PDF: o índice da página (a partir de 0). EPUB: a posição do capítulo na ordem de leitura (a partir de 0).
        public var index: Int
        /// PDF: o rótulo da página como o documento a chama ("iv", "12"). EPUB: o título do capítulo no sumário, ou vazio.
        public var label: String
        public var text: String

        public init(index: Int, label: String, text: String) {
            self.index = index
            self.label = label
            self.text = text
        }
    }

    public var kind: Kind
    public var segments: [Segment]
    /// A extração parou num teto (páginas, texto ou tempo) antes do fim do documento.
    public var isTruncated: Bool
    /// O corte foi pelo TEMPO (Mac ocupado), não por um teto fixo: outra tentativa pode ir mais longe. Por isso fica fora do cache
    /// em disco (`CodingKeys`): um texto cortado pelo relógio gravado ali ficaria no lugar do livro inteiro para sempre.
    public var wasCutByTime = false

    private enum CodingKeys: String, CodingKey {
        case kind, segments, isTruncated
    }

    public init(kind: Kind, segments: [Segment] = [], isTruncated: Bool = false) {
        self.kind = kind
        self.segments = segments
        self.isTruncated = isTruncated
    }

    /// Tamanho do texto em bytes UTF-8 (O(1) por pedaço, ao contrário de `String.count`).
    public var textBytes: Int { segments.reduce(0) { $0 + $1.text.utf8.count } }
}

/// Onde, dentro de um documento, o termo da busca apareceu.
public struct SearchLocation: Equatable, Sendable {
    public var kind: DocumentText.Kind
    /// PDF: a página (a partir de 0). EPUB: a posição do capítulo na ordem de leitura (a partir de 0).
    public var index: Int
    public var label: String

    public init(kind: DocumentText.Kind, index: Int, label: String) {
        self.kind = kind
        self.index = index
        self.label = label
    }
}
