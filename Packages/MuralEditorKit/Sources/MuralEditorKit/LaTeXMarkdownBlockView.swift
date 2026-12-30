import Foundation
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// Renderiza um `FoldResult` com suporte a fórmulas LaTeX (`$…$` e `$$…$$`), mantendo o desenho nativo do `StretchMarkdownView`
/// nos blocos sem fórmulas. 100% SwiftUI/CoreGraphics (sem `NSViewRepresentable`), compatível com miniaturas, capas e efeitos.
public struct MarkdownMathView: View {
    private let result: FoldResult
    private let state: StretchState
    private let highlights: [Int: [ReadingHighlight]]
    private let toggleTask: ((Int) -> Void)?
    private let blockOffset: Int

    @Environment(\.stretchMarkdownStyle) private var style

    public init(
        result: FoldResult,
        state: StretchState? = nil,
        highlights: [ReadingHighlight] = [],
        toggleTask: ((Int) -> Void)? = nil,
        blockOffset: Int = 0
    ) {
        self.result = result
        self.state = state ?? StretchState(document: result.document)
        self.highlights = Dictionary(grouping: highlights, by: \.block)
        self.toggleTask = toggleTask
        self.blockOffset = blockOffset
    }

    public var body: some View {
        let blocks = ReadingBlock.blocks(for: result, state: state)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                blockView(block)
                    .padding(.top, spacing(before: block, after: index > 0 ? blocks[index - 1] : nil))
            }
        }
        .font(style.body)
    }

    @ViewBuilder
    private func blockView(_ block: ReadingBlock) -> some View {
        if Self.supportsMath(block.kind), LaTeXMath.containsMath(in: block.text) {
            LaTeXMarkdownBlockView(
                block: block,
                blockOffset: blockOffset,
                highlights: highlights[block.id] ?? [],
                toggleTask: toggleTask)
        } else {
            let segment = result.segmentation.segments[block.id]
            let single = Self.singleFold(segment: segment, block: block)
            let localMarks = (highlights[block.id] ?? []).map {
                ReadingHighlight(block: 0, range: $0.range, isCurrent: $0.isCurrent)
            }
            if let toggleTask, case .listItem(.task, _) = block.kind {
                StretchMarkdownView(result: single, state: .constant(StretchState(document: single.document)))
                    .stretchMarkdownTaskToggle { _ in toggleTask(blockOffset + block.id) }
                    .stretchMarkdownHighlights(localMarks)
                    .accessibilityIdentifier("stretch-task-\(blockOffset + block.id)")
            } else {
                StretchMarkdownView(result: single, state: Self.singleState(for: single, isOpen: block.isOpen))
                    .stretchMarkdownHighlights(localMarks)
            }
        }
    }

    private func spacing(before block: ReadingBlock, after previous: ReadingBlock?) -> Double {
        guard let previous else { return 0 }
        if case .listItem = block.kind, case .listItem = previous.kind {
            return style.blockSpacing / 3
        }
        return style.blockSpacing
    }

    private static func supportsMath(_ kind: ReadingBlock.Kind) -> Bool {
        switch kind {
        case .paragraph, .heading, .listItem, .blockQuote: true
        case .codeBlock, .table, .thematicBreak, .image: false
        }
    }

    private static func singleFold(segment: Segment, block: ReadingBlock) -> FoldResult {
        if block.stretch != nil {
            let segmentation = TextSegmenter.segment(segment.text)
            return StretchFolder.foldWithFirstSentence(segmentation)
        }
        return NoteFolding.unfolded(segment.text)
    }

    private static func singleState(for fold: FoldResult, isOpen: Bool) -> StretchState {
        var state = StretchState(document: fold.document)
        if isOpen, let id = fold.document.stretchIDs.first { state.toggle(id) }
        return state
    }
}

/// Desenha um bloco Markdown (parágrafo, título, item de lista ou citação) que contém fórmulas LaTeX em linha ou em bloco.
struct LaTeXMarkdownBlockView: View {
    let block: ReadingBlock
    let blockOffset: Int
    let highlights: [ReadingHighlight]
    let toggleTask: ((Int) -> Void)?

    @Environment(\.stretchMarkdownStyle) private var style
    @Environment(\.mathFontMetrics) private var metrics
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        switch block.kind {
        case .paragraph:
            flow(for: block.text, fontSize: metrics.body)
        case .heading(let level):
            flow(for: block.text, fontSize: metrics.heading(level: level))
                .font(style.heading(level: level))
                .accessibilityAddTraits(.isHeader)
        case .blockQuote:
            flow(for: block.text, fontSize: metrics.body)
                .foregroundStyle(.secondary)
                .padding(.leading, style.indent * 0.75)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: max(2, style.indent / 6))
                }
        case .listItem(let marker, let depth):
            listItem(marker: marker, depth: depth)
        case .codeBlock, .table, .thematicBreak, .image:
            Text(verbatim: block.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func listItem(marker: ReadingBlock.ListMarker?, depth: Int) -> some View {
        let row = HStack(alignment: .firstTextBaseline, spacing: style.indent / 3) {
            Group {
                switch marker {
                case .bullet:
                    Text(verbatim: "•")
                case .ordered(let number):
                    Text(verbatim: "\(number).").monospacedDigit()
                case .task(let isDone):
                    Image(systemName: isDone ? "checkmark.square" : "square")
                        .accessibilityLabel(isDone ? Text("Feito", bundle: #bundle) : Text("A fazer", bundle: #bundle))
                case nil:
                    Text(verbatim: "")
                }
            }
            .frame(minWidth: style.indent, alignment: .trailing)
            flow(for: block.text, fontSize: metrics.body)
        }

        Group {
            if let toggleTask, case .task(let isDone) = marker {
                Button(action: { toggleTask(blockOffset + block.id) }) { row.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.spokenPlainText(for: block.text))
                    .accessibilityValue(isDone ? Text("Feita", bundle: #bundle) : Text("A fazer", bundle: #bundle))
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityIdentifier("stretch-task-\(blockOffset + block.id)")
                    .help(isDone ? Text("Desmarcar a tarefa", bundle: #bundle) : Text("Marcar a tarefa como feita", bundle: #bundle))
            } else {
                row.accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, Double(depth) * style.indent)
    }

    private enum FlowChunk {
        case inline(AttributedString)
        case display(LaTeXMath.Formula, highlight: Color?)
    }

    @ViewBuilder
    private func flow(for text: String, fontSize: CGFloat) -> some View {
        let (content, formulas) = MarkdownMathInline.attributed(text, style: style, highlights: highlights)
        let chunks = chunks(of: content, formulas: formulas)
        if chunks.count == 1, case .inline(let content) = chunks[0] {
            inlineRunView(content, formulas: formulas, fontSize: fontSize)
        } else {
            VStack(alignment: .leading, spacing: max(4, style.blockSpacing * 0.5)) {
                ForEach(Array(chunks.enumerated()), id: \.offset) { _, chunk in
                    switch chunk {
                    case .inline(let content):
                        inlineRunView(content, formulas: formulas, fontSize: fontSize)
                    case .display(let formula, let highlight):
                        displayFormulaView(formula, fontSize: fontSize, highlight: highlight)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Cada `$$…$$` ocupa um trecho só seu; o texto entre elas corre em linha, sem as quebras encostadas na equação.
    private func chunks(of content: AttributedString, formulas: [LaTeXMath.Formula]) -> [FlowChunk] {
        var chunks: [FlowChunk] = []
        var start = content.startIndex

        func appendInline(until end: AttributedString.Index) {
            var inline = content[start..<end]
            while let first = inline.characters.first, first.isNewline {
                inline = inline[inline.characters.index(after: inline.startIndex)...]
            }
            while let last = inline.characters.last, last.isNewline {
                inline = inline[..<inline.characters.index(before: inline.endIndex)]
            }
            if !inline.characters.isEmpty { chunks.append(.inline(AttributedString(inline))) }
        }

        for (index, range) in content.runs[LaTeXMath.FormulaIndex.self] {
            guard let index, formulas[index].mode == .display else { continue }
            appendInline(until: range.lowerBound)
            let colors = content[range].runs.compactMap(\.swiftUI.backgroundColor)
            let highlight = colors.contains(style.currentHighlightColor) ? style.currentHighlightColor : colors.first
            chunks.append(.display(formulas[index], highlight: highlight))
            start = range.upperBound
        }
        appendInline(until: content.endIndex)
        return chunks
    }

    @ViewBuilder
    private func inlineRunView(_ content: AttributedString, formulas: [LaTeXMath.Formula], fontSize: CGFloat) -> some View {
        let built = buildInlineText(content, formulas: formulas, fontSize: fontSize)
        if built.hasLinks {
            built.text
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            built.text
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(built.spoken)
        }
    }

    private func buildInlineText(
        _ content: AttributedString, formulas: [LaTeXMath.Formula], fontSize: CGFloat
    ) -> (text: Text, spoken: String, hasLinks: Bool) {
        var combined: Text?
        var spoken = ""
        var hasLinks = false

        func append(_ next: Text) {
            if let existing = combined {
                // Interpolação no lugar do `+` depreciado em SwiftUI.
                combined = Text("\(existing)\(next)")
            } else {
                combined = next
            }
        }

        for (index, range) in content.runs[LaTeXMath.FormulaIndex.self] {
            let piece = AttributedString(content[range])
            let isLink = piece.runs.contains { $0.link != nil }
            if isLink { hasLinks = true }
            // Dentro de um link a fórmula fica escrita: uma imagem no meio do texto não recebe o clique.
            if let index, !isLink, let rendered = LaTeXMathRenderer.render(formulas[index], fontSize: fontSize, scale: displayScale) {
                let description = LaTeXMath.spokenDescription(for: formulas[index].latex)
                spoken.append(description)
                let image = Image(rendered.cgImage, scale: rendered.scale, label: Text(verbatim: description))
                    .renderingMode(.template)
                append(Text(image).baselineOffset(-rendered.baselineFromBottom))
            } else {
                spoken.append(String(piece.characters))
                append(Text(piece))
            }
        }
        return (combined ?? Text(verbatim: ""), spoken, hasLinks)
    }

    @ViewBuilder
    private func displayFormulaView(_ formula: LaTeXMath.Formula, fontSize: CGFloat, highlight: Color?) -> some View {
        let displaySize = min(fontSize * 1.15, 96)
        if let rendered = LaTeXMathRenderer.render(formula, fontSize: displaySize, scale: displayScale) {
            let spoken = LaTeXMath.spokenDescription(for: formula.latex)
            Image(decorative: rendered.cgImage, scale: rendered.scale)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(rendered.pointSize, contentMode: .fit)
                .frame(maxWidth: rendered.pointSize.width, maxHeight: rendered.pointSize.height)
                .padding(.vertical, 4)
                .padding(.horizontal, highlight == nil ? 0 : 4)
                .background {
                    if let highlight {
                        RoundedRectangle(cornerRadius: 4).fill(highlight)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        } else {
            Text(verbatim: formula.raw)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func spokenPlainText(for text: String) -> String {
        let (content, formulas) = LaTeXMath.markdown(text)
        return content.runs[LaTeXMath.FormulaIndex.self].map { index, range in
            if let index, LaTeXMathRenderer.canRender(formulas[index]) {
                return LaTeXMath.spokenDescription(for: formulas[index].latex)
            }
            return String(content[range].characters)
        }.joined()
    }
}

// MARK: - Marca-texto e realces no Markdown em linha com fórmulas

enum MarkdownMathInline {
    /// O texto do bloco pronto para a tela; as fórmulas seguem nele como texto original, para os realces contarem as mesmas posições.
    static func attributed(
        _ source: String,
        style: StretchMarkdownStyle,
        highlights: [ReadingHighlight]
    ) -> (text: AttributedString, formulas: [LaTeXMath.Formula]) {
        let (plain, formulas) = LaTeXMath.markdown(source)
        guard style.markColor != nil || !highlights.isEmpty else { return (plain, formulas) }
        let marked = marked(plain)
        var attributed = marked.text
        var position: (_ offset: Int, _ isEnd: Bool) -> Int = { offset, _ in offset }
        if let markColor = style.markColor {
            paint(marked.marks, with: markColor, in: &attributed)
        } else if !marked.delimiters.isEmpty {
            attributed = plain
            position = { offset, isEnd in
                let skipped = 2 * marked.delimiters.count(where: { isEnd ? $0 < offset : $0 <= offset })
                let (sum, overflow) = offset.addingReportingOverflow(skipped)
                return overflow ? Int.max : sum
            }
        }
        for isCurrent in [false, true] {
            let ranges = highlights.compactMap { mark -> Range<Int>? in
                guard mark.isCurrent == isCurrent else { return nil }
                let lower = position(mark.range.lowerBound, false)
                let upper = position(mark.range.upperBound, true)
                return lower < upper ? lower..<upper : nil
            }
            paint(ranges, with: isCurrent ? style.currentHighlightColor : style.highlightColor, in: &attributed)
        }
        return (attributed, formulas)
    }

    private struct MarkedText {
        let text: AttributedString
        let marks: [Range<Int>]
        let delimiters: [Int]
    }

    private static func marked(_ parsed: AttributedString) -> MarkedText {
        guard String(parsed.characters).contains("==") else {
            return MarkedText(text: parsed, marks: [], delimiters: [])
        }
        let chars = Array(parsed.characters)
        // O `==` de um código ou de uma fórmula é conteúdo, não marca-texto.
        var isLiteral: [Bool] = []
        isLiteral.reserveCapacity(chars.count)
        for run in parsed.runs {
            let flag = run.inlinePresentationIntent?.contains(.code) == true || run[LaTeXMath.FormulaIndex.self] != nil
            isLiteral.append(contentsOf: repeatElement(flag, count: parsed.characters[run.range].count))
        }
        let starts = markPairs(in: chars, isLiteral: isLiteral).flatMap { [$0.open, $0.close] }
        guard !starts.isEmpty else { return MarkedText(text: parsed, marks: [], delimiters: []) }

        var text = AttributedString()
        var delimiters: [Int] = []
        var index = parsed.startIndex
        var position = 0
        for start in starts {
            let delimiter = parsed.characters.index(index, offsetBy: start - position)
            text.append(AttributedString(parsed[index..<delimiter]))
            index = parsed.characters.index(delimiter, offsetBy: 2)
            position = start + 2
            delimiters.append(start - 2 * delimiters.count)
        }
        text.append(AttributedString(parsed[index...]))
        let marks = stride(from: 0, to: delimiters.count, by: 2).map { delimiters[$0]..<delimiters[$0 + 1] }
        return MarkedText(text: text, marks: marks, delimiters: delimiters)
    }

    private static func markPairs(in chars: [Character], isLiteral: [Bool]) -> [(open: Int, close: Int)] {
        var pairs: [(open: Int, close: Int)] = []
        var open: Int?
        var lineHasText = false
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if ch == "=", !isLiteral[index] {
                var end = index
                while end < chars.count, chars[end] == "=", !isLiteral[end] { end += 1 }
                if end - index == 2 {
                    let before = index > 0 ? chars[index - 1] : nil
                    let after = end < chars.count ? chars[end] : nil
                    let canOpen = after.map { !$0.isWhitespace } == true && before?.isWordLike != true
                    let canClose = before.map { !$0.isWhitespace } == true && after?.isWordLike != true
                    if let start = open, canClose {
                        pairs.append((start, index))
                        open = nil
                    } else if canOpen {
                        open = index
                    }
                }
                lineHasText = true
                index = end
                continue
            }
            if ch.isNewline {
                if !lineHasText { open = nil }
                lineHasText = false
            } else if ch != " " && ch != "\t" {
                lineHasText = true
            }
            index += 1
        }
        return pairs
    }

    private static func paint(_ ranges: [Range<Int>], with color: Color, in text: inout AttributedString) {
        guard !ranges.isEmpty else { return }
        let count = text.characters.count
        var spans: [Range<AttributedString.Index>] = []
        var index = text.startIndex
        var position = 0
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = max(range.lowerBound, 0)
            let upper = min(range.upperBound, count)
            guard lower < upper else { continue }
            index = text.characters.index(index, offsetBy: lower - position)
            position = lower
            spans.append(index..<text.characters.index(index, offsetBy: upper - lower))
        }
        for span in spans {
            text[span].backgroundColor = color
        }
    }
}

extension Character {
    fileprivate var isWordLike: Bool { isLetter || isNumber }
}
