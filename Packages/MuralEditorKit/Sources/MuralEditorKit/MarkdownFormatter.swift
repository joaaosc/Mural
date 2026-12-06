import Foundation
import MuralKit

/// A formatação do Markdown do editor: funções puras de (texto, seleção) para (texto, seleção), as mesmas para o editor de texto
/// (no Mural e no Editor do Buvard) e para a nota editada dentro do mural.
///
/// As posições são unidades UTF-16 (as do `NSRange`). Toda ação devolve `nil` quando não muda nada, para quem chama não registrar
/// um passo de desfazer vazio. As linhas que são só uma imagem ou um cartão embutido nunca ganham marcador nem ênfase, e o que fica
/// dentro de um bloco de código não ganha ênfase.
public nonisolated enum MarkdownFormatter {
    /// Aplica a ação à seleção (sem seleção, à linha ou à palavra onde está o cursor, conforme a ação).
    public static func apply(_ command: MarkdownCommand, to text: String, selection: Range<Int>) -> MarkdownEdit? {
        let source = MarkdownSource(text)
        let selection = source.clamp(selection)
        switch command {
        case .inline(let style): return toggle(style, in: source, selection: selection)
        case .paragraph(let style): return setParagraph(style, in: source, selection: selection)
        case .list(let style): return toggleList(style, in: source, selection: selection)
        case .divider: return insertBlock("---", selecting: nil, in: source, selection: selection)
        case .table: return insertBlock(tableTemplate, selecting: tablePlaceholder, in: source, selection: selection)
        case .link(let url): return link(url, in: source, selection: selection)
        }
    }

    /// O que vale na seleção: os estilos de linha que envolvem todo o trecho selecionado, e o parágrafo e a lista da primeira linha.
    public static func state(of text: String, selection: Range<Int>) -> MarkdownFormattingState {
        let source = MarkdownSource(text)
        let selection = source.clamp(selection)
        let first = source.affectedLines(selection).lowerBound
        var state = MarkdownFormattingState()
        if source.fence(ofLine: first) != nil {
            state.paragraph = .code
            return state
        }
        switch source.lines[first].kind {
        case .heading(let level): state.paragraph = level == 1 ? .heading1 : level == 2 ? .heading2 : .heading3
        case .quote: state.paragraph = .quote
        case .bullet: state.list = .bullet
        case .task: state.list = .task
        case .ordered: state.list = .numbered
        case .plain: break
        }
        let segments = segments(in: source, selection: selection, shrinkingMarkersOf: nil)
        guard !segments.isEmpty else { return state }
        for style in MarkdownInlineStyle.allCases
        where segments.allSatisfy({ segment in enclosingSpan(of: style, around: segment, in: source) != nil }) {
            state.inline.insert(style)
        }
        return state
    }

    /// Enter num item de lista ou numa citação: a linha seguinte começa com o mesmo marcador (o número seguinte, a caixa de tarefa
    /// vazia), com o mesmo recuo. Num item vazio, o marcador sai e a lista acaba ali. `nil`: o Enter de sempre.
    public static func continueBlock(in text: String, selection: Range<Int>) -> MarkdownEdit? {
        let source = MarkdownSource(text)
        let selection = source.clamp(selection)
        guard selection.isEmpty else { return nil }
        let index = source.lineIndex(containing: selection.lowerBound)
        let line = source.lines[index]
        guard source.fence(ofLine: index) == nil, line.isList || line.kind == .quote,
            selection.lowerBound >= line.markerEnd
        else { return nil }
        var edits = MarkdownEdits()
        if line.hasEmptyContent(in: source.units) {
            edits.delete(line.start..<line.end)
            return result(source, edits, selection: line.start..<line.start)
        }
        let marker: [UInt16] =
            switch line.kind {
            case .bullet(let character): [character, MarkdownUnits.space]
            case .task(let character, _): [character, MarkdownUnits.space] + MarkdownUnits.of("[ ] ")
            case .ordered(let number, let delimiter): MarkdownUnits.of(String(number + 1)) + [delimiter, MarkdownUnits.space]
            case .quote: MarkdownUnits.of("> ")
            case .plain, .heading: []
            }
        let piece = [MarkdownUnits.newline] + Array(source.units[line.start..<line.indentEnd]) + marker
        edits.insert(piece, at: selection.lowerBound)
        let cursor = selection.lowerBound + piece.count
        return result(source, edits, selection: cursor..<cursor)
    }

    /// Tab e ⇧Tab com o cursor ou a seleção só em itens de lista: o item vira filho do item de cima (o recuo passa a ser a coluna
    /// onde o texto do irmão de cima começa, a regra do CommonMark), ou volta um nível. Fora de uma lista, `nil` (a tabulação de
    /// sempre); numa lista sem para onde ir, o texto volta igual e a tecla não faz nada.
    public static func indent(in text: String, selection: Range<Int>, outdent: Bool) -> MarkdownEdit? {
        let source = MarkdownSource(text)
        let selection = source.clamp(selection)
        let items = source.affectedLines(selection).filter { !source.lines[$0].isBlank }
        guard let firstIndex = items.first,
            items.allSatisfy({ source.lines[$0].isList && source.fence(ofLine: $0) == nil })
        else { return nil }
        let unchanged = MarkdownEdit(text: text, selection: selection)
        let first = source.lines[firstIndex]
        let above = listLinesAbove(firstIndex, in: source)
        var edits = MarkdownEdits()
        if outdent {
            guard first.indentWidth > 0 else { return unchanged }
            let parent = above.first { $0.indentWidth < first.indentWidth }?.indentWidth ?? 0
            let delta = first.indentWidth - parent
            for index in items {
                let line = source.lines[index]
                edits.delete(line.start..<(line.start + min(delta, line.indentWidth)))
            }
        } else {
            guard let sibling = above.first(where: { $0.indentWidth <= first.indentWidth }) else { return unchanged }
            let delta = (sibling.markerEnd - sibling.start) - first.indentWidth
            guard delta > 0 else { return unchanged }
            for index in items {
                edits.insert([UInt16](repeating: MarkdownUnits.space, count: delta), at: source.lines[index].start)
            }
        }
        return result(source, edits, selection: mappedLines(selection, edits)) ?? unchanged
    }

    /// Há texto de uma linha só selecionado, que o link pode envolver.
    public static func wrapsSelectionInLink(_ text: String, selection: Range<Int>) -> Bool {
        let source = MarkdownSource(text)
        let selection = source.clamp(selection)
        return !selection.isEmpty && linkSegment(in: source, selection: selection) != nil
    }

    /// Os trechos que o campo mostra com outra fonte: o código (blocos cercados inteiros e código em linha, com os marcadores) e as
    /// linhas de título. Em ordem e sem se sobrepor.
    static func styleRuns(in text: String) -> [(range: Range<Int>, style: MarkdownRunStyle)] {
        let source = MarkdownSource(text)
        var runs: [(range: Range<Int>, style: MarkdownRunStyle)] = []
        for fence in source.fences {
            runs.append((range: source.lines[fence.open].start..<source.lines[fence.lastLine].end, style: .code))
        }
        for (index, line) in source.lines.enumerated() where source.fence(ofLine: index) == nil {
            if case .heading = line.kind {
                runs.append((range: line.start..<line.end, style: .heading))
                continue
            }
            for span in source.codeSpans(in: line.markerEnd..<line.end) {
                runs.append((range: span.open.lowerBound..<span.close.upperBound, style: .code))
            }
        }
        return runs.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    // MARK: Ênfase

    private static func toggle(_ style: MarkdownInlineStyle, in source: MarkdownSource, selection: Range<Int>) -> MarkdownEdit? {
        let (character, width) = style.marker
        let segments = segments(in: source, selection: selection, shrinkingMarkersOf: character)
        guard let firstSegment = segments.first, let lastSegment = segments.last else { return nil }
        let removals = segments.map { segment in
            enclosingSpan(of: style, around: segment, in: source).map { ($0.open, $0.close) }
                ?? adjacentMarkers(of: style, around: segment, in: source)
        }
        // A seleção passa a cobrir só o texto formatado: sem os espaços das pontas e sem o marcador de bloco da linha.
        let start = max(selection.lowerBound, firstSegment.lowerBound)
        let trimmed = start..<max(start, min(selection.upperBound, lastSegment.upperBound))
        var edits = MarkdownEdits()
        if removals.allSatisfy({ $0 != nil }) {
            for case (let open, let close)? in removals {
                edits.delete(open)
                edits.delete(close)
            }
            return result(source, edits, selection: mapped(trimmed, edits, startAfter: true, endAfter: false))
        }
        let marker = [UInt16](repeating: character, count: width)
        for (segment, removal) in zip(segments, removals) where removal == nil {
            if segment.isEmpty {
                // Cursor sem seleção: o par entra vazio, com o cursor no meio, para escrever já com o estilo.
                edits.insert(marker + marker, at: segment.lowerBound)
                let cursor = segment.lowerBound + width
                return result(source, edits, selection: cursor..<cursor)
            }
            edits.insert(marker, at: segment.lowerBound)
            edits.insert(marker, at: segment.upperBound)
        }
        return result(source, edits, selection: mapped(trimmed, edits, startAfter: true, endAfter: false))
    }

    /// O trecho de cada linha que a ênfase envolve: a seleção sem os espaços das pontas e sem o marcador de bloco (o cursor, sozinho,
    /// fica onde está). Marcadores do próprio estilo nas pontas do trecho contam como de fora (`**abc**` inteiro selecionado tira o
    /// negrito; numa seleção de várias linhas, o fechamento da primeira e a abertura da última). Linhas de imagem e de bloco de
    /// código ficam de fora.
    private static func segments(
        in source: MarkdownSource, selection: Range<Int>, shrinkingMarkersOf character: UInt16?
    ) -> [Range<Int>] {
        let units = source.units
        var segments: [Range<Int>] = []
        for index in source.affectedLines(selection) {
            let line = source.lines[index]
            guard !source.isProtected(index), source.fence(ofLine: index) == nil else { continue }
            if selection.isEmpty {
                let cursor = min(max(selection.lowerBound, line.markerEnd), line.end)
                return [cursor..<cursor]
            }
            var lower = max(selection.lowerBound, line.markerEnd)
            var upper = min(selection.upperBound, line.end)
            while lower < upper, MarkdownUnits.isWhitespace(units[lower]) { lower += 1 }
            while upper > lower, MarkdownUnits.isWhitespace(units[upper - 1]) { upper -= 1 }
            guard lower < upper else { continue }
            if let character {
                let leading = units[lower..<upper].prefix { $0 == character }.count
                let trailing = units[lower..<upper].reversed().prefix { $0 == character }.count
                if upper - lower > leading + trailing {
                    lower += leading
                    upper -= trailing
                }
            }
            segments.append(lower..<upper)
        }
        return segments
    }

    /// O trecho do estilo, na linha do segmento, que o envolve (o mais de dentro).
    private static func enclosingSpan(
        of style: MarkdownInlineStyle, around segment: Range<Int>, in source: MarkdownSource
    ) -> MarkdownInlineSpan? {
        let line = source.lines[source.lineIndex(containing: segment.lowerBound)]
        return source.spans(of: style, in: line.markerEnd..<line.end)
            .filter { $0.encloses(segment) }
            .max { $0.content.lowerBound < $1.content.lowerBound }
    }

    /// Marcadores colados ao segmento que a leitura não pareou (o par vazio `****` do cursor, por exemplo).
    private static func adjacentMarkers(
        of style: MarkdownInlineStyle, around segment: Range<Int>, in source: MarkdownSource
    ) -> (Range<Int>, Range<Int>)? {
        let line = source.lines[source.lineIndex(containing: segment.lowerBound)]
        let (character, width) = style.marker
        let before = source.units[line.markerEnd..<segment.lowerBound].reversed().prefix { $0 == character }.count
        let after = source.units[segment.upperBound..<line.end].prefix { $0 == character }.count
        let run = min(before, after)
        let applied =
            switch style {
            case .italic: run == 1 || run >= 3
            case .bold, .strikethrough, .code, .highlight: run >= width
            }
        guard applied else { return nil }
        return ((segment.lowerBound - width)..<segment.lowerBound, segment.upperBound..<(segment.upperBound + width))
    }

    // MARK: Parágrafo e listas

    private static func setParagraph(
        _ style: MarkdownParagraphStyle, in source: MarkdownSource, selection: Range<Int>
    ) -> MarkdownEdit? {
        let affected = source.affectedLines(selection)
        let touched = source.fences.filter { $0.lines.overlaps(affected) }
        if !touched.isEmpty {
            // Dentro de um bloco de código: o bloco sai; outro estilo pedido vale para as mesmas linhas, na mesma ação (um ⌘Z).
            guard let unfenced = unfence(touched, in: source, selection: selection) else { return nil }
            guard style != .code, style != .body else { return unfenced }
            return setParagraph(style, in: MarkdownSource(unfenced.text), selection: unfenced.selection) ?? unfenced
        }
        if style == .code { return fence(affected, in: source, selection: selection) }
        let targets = blockTargets(affected, in: source)
        guard !targets.isEmpty else { return nil }
        let alreadyApplied = targets.allSatisfy { matches(style, source.lines[$0].kind) }
        guard !(alreadyApplied && style == .body) else { return nil }
        let marker = alreadyApplied ? [] : paragraphMarker(style)
        var edits = MarkdownEdits()
        for index in targets {
            let line = source.lines[index]
            guard alreadyApplied || !matches(style, line.kind), !(marker.isEmpty && line.kind == .plain) else { continue }
            edits.replace(line.start..<line.markerEnd, with: marker)
        }
        if style == .quote, !alreadyApplied, let first = targets.first, let last = targets.last {
            // Linhas em branco no meio continuam dentro da mesma citação; a que já é alvo (linha em branco sozinha) já ganhou o
            // marcador acima, e uma segunda troca no mesmo trecho usaria posições velhas.
            for index in first...last where source.lines[index].isBlank && !targets.contains(index) {
                edits.replace(source.lines[index].start..<source.lines[index].end, with: [MarkdownUnits.greaterThan])
            }
        }
        return result(source, edits, selection: mappedLines(selection, edits))
    }

    private static func toggleList(_ style: MarkdownListStyle, in source: MarkdownSource, selection: Range<Int>) -> MarkdownEdit? {
        let affected = source.affectedLines(selection)
        let touched = source.fences.filter { $0.lines.overlaps(affected) }
        if !touched.isEmpty {
            guard let unfenced = unfence(touched, in: source, selection: selection) else { return nil }
            return toggleList(style, in: MarkdownSource(unfenced.text), selection: unfenced.selection) ?? unfenced
        }
        let targets = blockTargets(affected, in: source)
        guard !targets.isEmpty else { return nil }
        let alreadyApplied = targets.allSatisfy { matches(style, source.lines[$0].kind) }
        var edits = MarkdownEdits()
        var numbers: [Int: Int] = [:]
        for index in targets {
            let line = source.lines[index]
            if alreadyApplied {
                edits.delete(line.start..<line.markerEnd)
                continue
            }
            // Um item que já era de lista guarda o recuo (o nível); o resto começa na margem.
            let indent = line.isList ? line.indentWidth : 0
            let marker: String
            switch style {
            case .bullet:
                marker = "- "
            case .task:
                if case .task = line.kind { continue }
                marker = "- [ ] "
            case .numbered:
                numbers = numbers.filter { $0.key <= indent }
                let number = (numbers[indent] ?? 0) + 1
                numbers[indent] = number
                marker = "\(number). "
            }
            edits.replace((line.isList ? line.indentEnd : line.start)..<line.markerEnd, with: MarkdownUnits.of(marker))
        }
        return result(source, edits, selection: mappedLines(selection, edits))
    }

    /// As linhas que um estilo de bloco muda: as com texto, menos imagens; numa linha vazia sozinha, ela mesma (o marcador fica à
    /// espera do texto).
    private static func blockTargets(_ affected: ClosedRange<Int>, in source: MarkdownSource) -> [Int] {
        let targets = affected.filter { !source.lines[$0].isBlank && !source.isProtected($0) }
        guard targets.isEmpty, affected.count == 1, !source.isProtected(affected.lowerBound) else { return targets }
        return [affected.lowerBound]
    }

    private static func matches(_ style: MarkdownParagraphStyle, _ kind: MarkdownLine.Kind) -> Bool {
        switch (style, kind) {
        case (.body, .plain), (.heading1, .heading(1)), (.heading2, .heading(2)), (.heading3, .heading(3)), (.quote, .quote): true
        default: false
        }
    }

    private static func matches(_ style: MarkdownListStyle, _ kind: MarkdownLine.Kind) -> Bool {
        switch (style, kind) {
        case (.bullet, .bullet), (.task, .task), (.numbered, .ordered): true
        default: false
        }
    }

    private static func paragraphMarker(_ style: MarkdownParagraphStyle) -> [UInt16] {
        switch style {
        case .body, .code: []
        case .heading1: MarkdownUnits.of("# ")
        case .heading2: MarkdownUnits.of("## ")
        case .heading3: MarkdownUnits.of("### ")
        case .quote: MarkdownUnits.of("> ")
        }
    }

    // MARK: Bloco de código

    /// Cerca as linhas com três crases; numa linha vazia, abre um bloco vazio com o cursor dentro.
    private static func fence(_ affected: ClosedRange<Int>, in source: MarkdownSource, selection: Range<Int>) -> MarkdownEdit? {
        guard !affected.contains(where: source.isProtected) else { return nil }
        let first = source.lines[affected.lowerBound]
        let last = source.lines[affected.upperBound]
        let fenceUnits = MarkdownUnits.of("```")
        var edits = MarkdownEdits()
        if affected.count == 1, first.isBlank {
            edits.replace(first.start..<first.end, with: fenceUnits + [MarkdownUnits.newline, MarkdownUnits.newline] + fenceUnits)
            let cursor = first.start + fenceUnits.count + 1
            return result(source, edits, selection: cursor..<cursor)
        }
        edits.insert(fenceUnits + [MarkdownUnits.newline], at: first.start)
        edits.insert([MarkdownUnits.newline] + fenceUnits, at: last.end)
        if selection.isEmpty {
            let cursor = edits.map(selection.lowerBound, after: selection.lowerBound != last.end)
            return result(source, edits, selection: cursor..<cursor)
        }
        let bounded = selection.lowerBound..<max(selection.lowerBound, min(selection.upperBound, last.end))
        return result(source, edits, selection: mapped(bounded, edits, startAfter: true, endAfter: false))
    }

    /// Tira as cercas dos blocos; o conteúdo fica como estava.
    private static func unfence(_ fences: [MarkdownFence], in source: MarkdownSource, selection: Range<Int>) -> MarkdownEdit? {
        var edits = MarkdownEdits()
        func endWithBreak(_ index: Int) -> Int {
            index + 1 < source.lines.count ? source.lines[index + 1].start : source.lines[index].end
        }
        for fence in fences {
            let open = source.lines[fence.open]
            guard let close = fence.close else {
                edits.delete(open.start..<endWithBreak(fence.open))
                continue
            }
            if close == fence.open + 1 {
                edits.delete(open.start..<endWithBreak(close))
            } else {
                edits.delete(open.start..<source.lines[fence.open + 1].start)
                edits.delete(source.lines[close - 1].end..<source.lines[close].end)
            }
        }
        return result(source, edits, selection: mapped(selection, edits, startAfter: true, endAfter: false))
    }

    // MARK: Blocos inseridos e link

    /// O título da primeira coluna da tabela inserida: vem selecionado, para ser trocado ao digitar.
    private static var tablePlaceholder: String {
        String(
            localized: "Coluna 1", bundle: #bundle,
            comment:
                "Título da primeira coluna de uma tabela nova inserida no texto, que vem selecionado para a pessoa trocá-lo. Mantenha o número."
        )
    }

    /// A tabela nova: duas colunas e duas linhas, com os textos de exemplo no idioma de quem a insere.
    private static var tableTemplate: String {
        let secondColumn = String(
            localized: "Coluna 2", bundle: #bundle,
            comment: "Título da segunda coluna de uma tabela nova inserida no texto. Mantenha o número.")
        let cell = String(
            localized: "Célula", bundle: #bundle,
            comment: "Texto de exemplo de cada célula de uma tabela nova inserida no texto.")
        return ["| \(tablePlaceholder) | \(secondColumn) |", "| --- | --- |", "| \(cell) | \(cell) |", "| \(cell) | \(cell) |"]
            .joined(separator: "\n")
    }

    /// Põe o bloco num parágrafo próprio, separado do texto vizinho por linhas em branco (como os cartões embutidos): no lugar de uma
    /// linha vazia, ou depois da linha do cursor. Sem nada depois, deixa um parágrafo livre para continuar a escrever. Com
    /// `placeholder`, ele fica selecionado (o título da primeira coluna da tabela), para ser trocado ao digitar.
    private static func insertBlock(
        _ content: String, selecting placeholder: String?, in source: MarkdownSource, selection: Range<Int>
    ) -> MarkdownEdit? {
        let line = source.lines[source.lineIndex(containing: selection.upperBound)]
        var replaced = line.isBlank ? line.start..<line.end : line.end..<line.end
        let rest = source.units[replaced.upperBound...]
        let restIsBlank = rest.allSatisfy(MarkdownUnits.isWhitespace)
        if restIsBlank { replaced = replaced.lowerBound..<source.units.count }
        let before = source.string(0..<replaced.lowerBound)
        let after = source.string(replaced.upperBound..<source.units.count)
        var block = NoteImageMarkup.insertion(of: [content], after: before[...], before: after[...])
        if restIsBlank { block += "\n\n" }
        var edits = MarkdownEdits()
        edits.replace(replaced, with: MarkdownUnits.of(block))
        let start = replaced.lowerBound
        if let placeholder, let found = block.range(of: placeholder) {
            let lower = start + block.utf16.distance(from: block.startIndex, to: found.lowerBound)
            return result(source, edits, selection: lower..<(lower + placeholder.utf16.count))
        }
        // O cursor vai para o começo do texto que segue o bloco, depois das quebras que já estavam lá.
        let cursor = start + block.utf16.count + after.utf16.prefix { $0 == MarkdownUnits.newline }.count
        return result(source, edits, selection: cursor..<cursor)
    }

    private static func link(_ url: URL, in source: MarkdownSource, selection: Range<Int>) -> MarkdownEdit? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return nil }
        let replaced: Range<Int>
        let label: String
        if selection.isEmpty {
            // Mesmas recusas do `linkSegment`: o link no meio de uma imagem/cartão a quebraria, e numa cerca viraria texto literal.
            let line = source.lineIndex(containing: selection.lowerBound)
            guard !source.isProtected(line), source.fence(ofLine: line) == nil else { return nil }
            replaced = selection
            label = linkLabel(for: url)
        } else {
            guard let segment = linkSegment(in: source, selection: selection) else { return nil }
            replaced = segment
            label = source.string(segment)
        }
        let escaped = label.replacing("[", with: "\\[").replacing("]", with: "\\]")
        let piece = MarkdownUnits.of("[\(escaped)](\(NoteMarkdownExport.linkDestination(for: url)))")
        var edits = MarkdownEdits()
        edits.replace(replaced, with: piece)
        let cursor = replaced.lowerBound + piece.count
        return result(source, edits, selection: cursor..<cursor)
    }

    /// A seleção de uma linha só, sem os espaços das pontas, fora de imagens e de blocos de código.
    private static func linkSegment(in source: MarkdownSource, selection: Range<Int>) -> Range<Int>? {
        let affected = source.affectedLines(selection)
        guard affected.count == 1, !source.isProtected(affected.lowerBound), source.fence(ofLine: affected.lowerBound) == nil
        else { return nil }
        var lower = selection.lowerBound
        var upper = selection.upperBound
        while lower < upper, MarkdownUnits.isWhitespace(source.units[lower]) { lower += 1 }
        while upper > lower, MarkdownUnits.isWhitespace(source.units[upper - 1]) { upper -= 1 }
        return lower < upper ? lower..<upper : nil
    }

    /// O nome do site sem "www." (ou o endereço de e-mail), para um link inserido sem texto selecionado.
    private static func linkLabel(for url: URL) -> String {
        if url.scheme?.lowercased() == "mailto" { return url.absoluteString.dropFirst("mailto:".count).description }
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Resultado

    private static func result(_ source: MarkdownSource, _ edits: MarkdownEdits, selection: Range<Int>) -> MarkdownEdit? {
        guard !edits.isEmpty else { return nil }
        let units = edits.apply(to: source.units)
        guard units != source.units else { return nil }
        return MarkdownEdit(text: String(decoding: units, as: UTF16.self), selection: selection)
    }

    private static func mapped(_ selection: Range<Int>, _ edits: MarkdownEdits, startAfter: Bool, endAfter: Bool) -> Range<Int> {
        let lower = edits.map(selection.lowerBound, after: startAfter)
        let upper = selection.isEmpty ? lower : max(lower, edits.map(selection.upperBound, after: endAfter))
        return lower..<upper
    }

    /// A seleção depois de mudar marcadores de linha: o cursor vai junto com o texto; uma seleção que começava no começo da linha
    /// passa a incluir o marcador novo.
    private static func mappedLines(_ selection: Range<Int>, _ edits: MarkdownEdits) -> Range<Int> {
        selection.isEmpty
            ? mapped(selection, edits, startAfter: true, endAfter: true) : mapped(selection, edits, startAfter: false, endAfter: true)
    }

    /// Os itens de lista acima da linha, do mais próximo para o mais longe, até um parágrafo que não é de lista.
    private static func listLinesAbove(_ index: Int, in source: MarkdownSource) -> [MarkdownLine] {
        var result: [MarkdownLine] = []
        for line in source.lines[..<index].reversed() {
            if line.isList {
                result.append(line)
            } else if !line.isBlank {
                break
            }
        }
        return result
    }
}

/// Como o campo mostra um trecho do Markdown: o código em fonte mono, o título em negrito.
nonisolated enum MarkdownRunStyle: Equatable, Sendable {
    case code
    case heading
}
