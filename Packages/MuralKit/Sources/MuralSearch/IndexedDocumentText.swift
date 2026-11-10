import Darwin
import Foundation
import MuralKit

/// O texto de um documento pronto para ser buscado: as chaves de comparação (minúsculas, sem acento, sem diferença de
/// largura) de todos os pedaços, uma atrás da outra num buffer só de bytes UTF-8, separadas por um byte nulo.
///
/// Montá-lo custa uma passada de normalização sobre o texto todo, por isso é um valor à parte: quem extrai o monta FORA do
/// ator do índice e só entrega o resultado. A busca num buffer de bytes (`memmem`) é muito mais rápida que comparar `String`
/// caractere a caractere, e o byte nulo impede que um termo case atravessando duas páginas.
public struct IndexedDocumentText: Sendable {
    public let text: DocumentText
    /// Identifica de onde veio o texto (arquivo, tamanho, data): o indexador só refaz o documento quando isto muda.
    public let source: String
    private let keys: [UInt8]
    /// Onde cada pedaço começa em `keys`.
    private let offsets: [Int]

    public init(_ text: DocumentText, source: String) {
        self.text = text
        self.source = source
        var keys: [UInt8] = []
        var offsets: [Int] = []
        offsets.reserveCapacity(text.segments.count)
        for segment in text.segments {
            offsets.append(keys.count)
            keys.append(contentsOf: TagName.key(segment.text).utf8)
            keys.append(0)
        }
        self.keys = keys
        self.offsets = offsets
    }

    /// Memória que o texto ocupa no índice: o original e as chaves.
    var byteCount: Int { text.textBytes + keys.count }

    /// `value` já é uma chave (`TagName.key`), como todo termo da consulta.
    func contains(_ value: String) -> Bool {
        firstOffset(of: value) != nil
    }

    /// O pedaço (posição em `text.segments`) com a primeira ocorrência de qualquer um dos termos, na ordem do documento.
    func firstSegment(containingAnyOf values: [String]) -> Int? {
        guard let offset = values.compactMap({ firstOffset(of: $0) }).min() else { return nil }
        // O último pedaço que começa em `offset` ou antes.
        var low = 0
        var high = offsets.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if offsets[middle] <= offset { low = middle } else { high = middle - 1 }
        }
        return offsets.isEmpty ? nil : low
    }

    private func firstOffset(of value: String) -> Int? {
        guard !value.isEmpty, !keys.isEmpty else { return nil }
        var needle = value
        return needle.withUTF8 { needle in
            keys.withUnsafeBytes { haystack in
                guard let base = haystack.baseAddress, let found = memmem(base, haystack.count, needle.baseAddress, needle.count)
                else { return nil }
                return base.distance(to: UnsafeRawPointer(found))
            }
        }
    }
}
