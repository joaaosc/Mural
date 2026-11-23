import CryptoKit
import Foundation
import StretchText

/// Frases curtas escolhidas para um texto pelo modelo do aparelho, nas versões que o usavam, e guardadas no cartão:
/// continuam valendo nos cartões que as têm, até o texto mudar.
///
/// Vale apenas para o texto de origem exato (pelo hash) e para a mesma versão do
/// segmentador; fora disso, quem lê volta para a primeira frase.
public struct KeySentenceRecord: Codable, Hashable, Sendable {
    /// SHA-256 do texto de origem, em hexadecimal.
    public var sourceHash: String
    public var segmenterVersion: Int
    /// Escolha de cada bloco dobrado, pelo índice do bloco.
    public var choices: [Int: SentenceChoice]
    /// Blocos que ficaram sem dobrar porque a escolha falhou.
    public var failures: [Int: KeySentenceFailure]

    public init(
        source: String,
        choices: [Int: SentenceChoice],
        failures: [Int: KeySentenceFailure] = [:],
        segmenterVersion: Int = TextSegmenter.version
    ) {
        self.sourceHash = Self.hash(of: source)
        self.segmenterVersion = segmenterVersion
        self.choices = choices
        self.failures = failures
    }

    /// `true` quando as escolhas valem para este texto e este segmentador.
    public func matches(_ source: String) -> Bool {
        segmenterVersion == TextSegmenter.version && sourceHash == Self.hash(of: source)
    }

    /// As mesmas escolhas, falhas e versão do segmentador, com o hash de `source`.
    /// Só vale para um texto com os mesmos blocos e frases (como depois de marcar uma tarefa).
    public func rehashed(for source: String) -> KeySentenceRecord {
        KeySentenceRecord(
            source: source, choices: choices, failures: failures, segmenterVersion: segmenterVersion)
    }

    public static func hash(of source: String) -> String {
        SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
