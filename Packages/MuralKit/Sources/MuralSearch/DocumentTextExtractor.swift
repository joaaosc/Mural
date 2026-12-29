import Foundation
import MuralBook
import PDFKit

/// Tira o texto de um PDF ou de um EPUB para a busca. Síncrono e sem estado: quem chama o põe fora do ator principal e pode
/// cancelar a tarefa (a extração confere o cancelamento a cada página ou capítulo e lança `CancellationError`).
///
/// Documento protegido (PDF com senha ou sem permissão de cópia, EPUB com DRM), ilegível ou sem texto (PDF escaneado) volta
/// com zero pedaços: não é erro, só não há o que buscar.
public enum DocumentTextExtractor {
    public enum ExtractionError: Error {
        case imageRequiresAsyncExtraction
    }

    /// Os tetos de UM arquivo. Os números são folgados para um livro de verdade e baratos para um arquivo patológico.
    public struct Limits: Equatable, Sendable {
        /// Páginas de PDF ou capítulos de EPUB lidos. Um livro grande tem de 500 a 1 500 páginas; 2 500 cobre os raros de
        /// 2 000 e corta um arquivo de dezenas de milhares de páginas.
        public var maxUnits = 2_500
        /// Texto guardado, em bytes UTF-8. Um romance de 600 páginas tem cerca de 1,5 MB; 3 MiB dá folga de 2 vezes e mantém o
        /// índice em memória (texto e chave de busca) em dezenas de megabytes mesmo com muitos livros.
        public var maxTextBytes = 3 * 1024 * 1024
        /// Tempo de relógio. Um PDF de 1 000 páginas leva de 1 a 5 s; 20 s só estoura num arquivo problemático ou num Mac
        /// muito ocupado, e o app segue sem travar porque tudo roda em segundo plano.
        public var maxDuration: Duration = .seconds(20)
        /// Arquivos maiores que isto nem são abertos (um PDF de 300 MB é, na prática, só imagens).
        public var maxFileBytes = 300 * 1024 * 1024

        public init() {}

        public static let standard = Limits()
    }

    public static func extract(from url: URL, kind: DocumentText.Kind, limits: Limits = .standard) throws -> DocumentText {
        try Task.checkCancellation()
        guard kind != .image else { throw ExtractionError.imageRequiresAsyncExtraction }
        var result = DocumentText(kind: kind)
        guard let size = DocumentTextCache.stamp(of: url)?.size, size <= limits.maxFileBytes else { return result }
        var budget = Budget(limits: limits)
        switch kind {
        case .pdf: try extractPDF(url, into: &result, budget: &budget)
        case .epub: try extractEPUB(url, into: &result, budget: &budget)
        case .image: throw ExtractionError.imageRequiresAsyncExtraction
        }
        result.isTruncated = result.isTruncated || budget.isExhausted
        result.wasCutByTime = budget.timedOut
        return result
    }

    // MARK: PDF

    private static func extractPDF(_ url: URL, into result: inout DocumentText, budget: inout Budget) throws {
        guard let document = PDFDocument(url: url), !document.isLocked, document.allowsCopying else { return }
        for pageIndex in 0..<document.pageCount {
            try Task.checkCancellation()
            guard budget.canRead(unit: pageIndex) else { return }
            guard let page = document.page(at: pageIndex), let raw = page.string else { continue }
            let text = collapsingWhitespace(raw)
            guard !text.isEmpty else { continue }
            guard let kept = budget.take(text) else { return }
            result.segments.append(
                .init(index: pageIndex, label: page.label ?? "\(pageIndex + 1)", text: kept))
        }
    }

    // MARK: EPUB

    private static func extractEPUB(_ url: URL, into result: inout DocumentText, budget: inout Budget) throws {
        guard let archive = try? ZipArchive(url: url), let package = try? EpubPackage(archive: archive), !package.isProtected
        else { return }
        // Primeiro título do sumário de cada capítulo: o sumário é enfeite, e capítulo fora dele fica sem rótulo.
        var titles: [String: String] = [:]
        for entry in EpubOutline(package: package, archive: archive).entries where titles[entry.path] == nil {
            titles[entry.path] = entry.title
        }
        for (position, item) in package.spine().enumerated() {
            try Task.checkCancellation()
            guard budget.canRead(unit: position) else { return }
            // Capítulo ilegível some; o resto do livro continua.
            guard let chapter = try? EpubText(path: item.path, in: archive) else { continue }
            result.isTruncated = result.isTruncated || chapter.isTruncated
            guard !chapter.text.isEmpty else { continue }
            guard let kept = budget.take(chapter.text) else { return }
            result.segments.append(.init(index: position, label: titles[item.path] ?? "", text: kept))
        }
    }

    // MARK: Tetos

    /// O que ainda cabe no arquivo. Ao esgotar, `isExhausted` fica ligado e nada mais entra.
    private struct Budget {
        let limits: Limits
        let deadline: ContinuousClock.Instant
        var bytes = 0
        var isExhausted = false
        /// O relógio esgotou antes dos tetos fixos de páginas e de texto (esses cortam sempre no mesmo ponto; o relógio, não).
        var timedOut = false

        init(limits: Limits) {
            self.limits = limits
            deadline = ContinuousClock.now + limits.maxDuration
        }

        /// Pode ler a unidade (página ou capítulo) de posição `unit`? Acabar o documento não passa por aqui: o laço só sai
        /// sozinho no fim, e então nada foi cortado.
        mutating func canRead(unit: Int) -> Bool {
            if unit >= limits.maxUnits {
                isExhausted = true
            } else if ContinuousClock.now >= deadline {
                isExhausted = true
                timedOut = true
            }
            return !isExhausted
        }

        /// O texto que cabe (inteiro, ou cortado no teto de bytes), ou `nil` quando o teto já foi atingido.
        mutating func take(_ text: String) -> String? {
            let room = limits.maxTextBytes - bytes
            guard room > 0 else {
                isExhausted = true
                return nil
            }
            if text.utf8.count <= room {
                bytes += text.utf8.count
                return text
            }
            isExhausted = true
            // O corte cai no meio de um caractere de vários bytes? O Swift arredonda para baixo, até a fronteira anterior.
            let kept = String(text[..<text.utf8.index(text.utf8.startIndex, offsetBy: room)])
            bytes += kept.utf8.count
            return kept.isEmpty ? nil : kept
        }
    }

    /// Qualquer sequência de espaços e quebras vira um espaço só, sem espaço nas pontas; caracteres de controle somem (o texto
    /// de PDF traz nulos e quebras de página no meio das palavras).
    static func collapsingWhitespace(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = !scalars.isEmpty
            } else if scalar.properties.generalCategory != .control {
                if pendingSpace { scalars.append(" ") }
                pendingSpace = false
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }
}
