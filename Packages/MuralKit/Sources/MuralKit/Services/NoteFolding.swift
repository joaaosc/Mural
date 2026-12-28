import Foundation
import StretchText

/// Dobra o texto dos cartões com o StretchText: cada parágrafo de duas frases ou
/// mais mostra só a frase curta até o leitor abri-lo.
///
/// Só o corpo das notas e a abertura das listas dobram; post-its, legendas e
/// títulos ficam como estão. Com escolhas guardadas e válidas para o texto
/// (``KeySentenceRecord``), a frase curta é a escolhida; sem elas, a primeira.
public enum NoteFolding {
    /// O texto dobrável do cartão, ou `nil` quando ele não dobra.
    public static func source(of item: BoardItem) -> String? {
        let source: String? =
            switch item.kind {
            case .text: item.text
            case .checklist: item.checklist?.intro
            case .image, .video, .audio, .pdf, .book, .sticky, .folder, .link, .reminder, .music, .contact, .fileReference, .appLink,
                .table, .plot:
                nil
            }
        guard let source, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return source
    }

    /// O texto do cartão dobrado (todo à vista, com `folds` falso), ou `nil` quando ele não tem texto dobrável.
    public static func fold(for item: BoardItem, folds: Bool = true) -> FoldResult? {
        source(of: item).map { folds ? fold($0, record: item.keySentences) : unfolded($0) }
    }

    /// Reaplica as escolhas guardadas quando valem para `source`; senão, ou se
    /// alguma não couber mais no texto, dobra pela primeira frase.
    public static func fold(_ source: String, record: KeySentenceRecord?) -> FoldResult {
        let segmentation = TextSegmenter.segment(source)
        guard let record, record.matches(source),
            let result = try? StretchFolder.fold(segmentation, choices: record.choices, failures: record.failures)
        else { return StretchFolder.foldWithFirstSentence(segmentation) }
        return result
    }

    /// O texto sem nenhum trecho dobrado, todo à vista: o que a nota mostra com a dobra desligada (pelo ajuste ou só nela).
    public static func unfolded(_ source: String) -> FoldResult {
        unfolded(TextSegmenter.segment(source))
    }

    static func unfolded(_ segmentation: Segmentation) -> FoldResult {
        // Sem escolhas nem falhas, `fold` não tem o que recusar; a dobra pela primeira frase é só a reserva para nunca falhar.
        return (try? StretchFolder.fold(segmentation, choices: [:])) ?? StretchFolder.foldWithFirstSentence(segmentation)
    }
}
