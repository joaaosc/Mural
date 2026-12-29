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

    private enum FlowChunk: Identifiable {
        case inline(id: Int, segments: [InlinePiece])
        case display(id: Int, formula: LaTeXMath.Formula, highlight: Color?)

        var id: Int {
            switch self {
            case .inline(let id, _): id
            case .display(let id, _, _): id
            }
        }
    }

    private struct InlinePiece {
        let segment: LaTeXMath.Segment
        let plainOffset: Int
    }

    @ViewBuilder
    private func flow(for text: String, fontSize: CGFloat) -> some View {
        let chunks = buildChunks(from: text)
        if chunks.count == 1, case .inline(_, let pieces) = chunks[0] {
            inlineRunView(pieces, fontSize: fontSize)
        } else {
            VStack(alignment: .leading, spacing: max(4, style.blockSpacing * 0.5)) {
                ForEach(chunks) { chunk in
                    switch chunk {
                    case .inline(_, let pieces):
                        inlineRunView(pieces, fontSize: fontSize)
                    case .display(_, let formula, let highlight):
                        displayFormulaView(formula, fontSize: fontSize, highlight: highlight)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func buildChunks(from text: String) -> [FlowChunk] {
        let segments = LaTeXMath.parse(text)
        var chunks: [FlowChunk] = []
        var pending: [InlinePiece] = []
        var plainCursor = 0
        var nextID = 0

        func flushPending() {
            guard !pending.isEmpty else { return }
            let trimmed = Self.trimDisplayBoundaryNewlines(pending)
            if !trimmed.isEmpty {
                chunks.append(.inline(id: nextID, segments: trimmed))
                nextID += 1
            }
            pending.removeAll(keepingCapacity: true)
        }

        for segment in segments {
            switch segment {
            case .text(let chunk):
                let parsedCount = MarkdownMathInline.plainLength(of: chunk)
                pending.append(InlinePiece(segment: .text(chunk), plainOffset: plainCursor))
                plainCursor += parsedCount
            case .math(let formula):
                let rawCount = formula.raw.count
                if formula.mode == .display {
                    flushPending()
                    let highlight = highlightColor(covering: plainCursor..<(plainCursor + rawCount))
                    chunks.append(.display(id: nextID, formula: formula, highlight: highlight))
                    nextID += 1
                } else {
                    pending.append(InlinePiece(segment: .math(formula), plainOffset: plainCursor))
                }
                plainCursor += rawCount
            }
        }
        flushPending()
        return chunks
    }

    /// Remove quebras de linha puras encostadas em `$$…$$`, evitando linhas em branco artificiais acima ou abaixo da equação.
    private static func trimDisplayBoundaryNewlines(_ pieces: [InlinePiece]) -> [InlinePiece] {
        var result = pieces
        if let first = result.first, case .text(let text) = first.segment {
            let trimmed = String(text.drop(while: \.isNewline))
            let removed = text.count - trimmed.count
            if trimmed.isEmpty {
                result.removeFirst()
            } else if removed > 0 {
                result[0] = InlinePiece(segment: .text(trimmed), plainOffset: first.plainOffset + removed)
            }
        }
        if let last = result.last, case .text(let text) = last.segment {
            let trimmed = String(text.reversed().drop(while: \.isNewline).reversed())
            if trimmed.isEmpty {
                result.removeLast()
            } else if trimmed.count != text.count {
                result[result.count - 1] = InlinePiece(segment: .text(trimmed), plainOffset: last.plainOffset)
            }
        }
        return result
    }

    @ViewBuilder
    private func inlineRunView(_ pieces: [InlinePiece], fontSize: CGFloat) -> some View {
        let built = buildInlineText(pieces, fontSize: fontSize)
        if built.hasLinks {
            built.text
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            built.text
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(built.spoken)
        }
    }

    private func buildInlineText(_ pieces: [InlinePiece], fontSize: CGFloat) -> (text: Text, spoken: String, hasLinks: Bool) {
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

        for piece in pieces {
            switch piece.segment {
            case .text(let chunk):
                let attributed = MarkdownMathInline.attributed(
                    chunk,
                    style: style,
                    highlights: highlights,
                    baseOffset: piece.plainOffset)
                if attributed.runs.contains(where: { $0.link != nil }) { hasLinks = true }
                spoken.append(String(attributed.characters))
                append(Text(attributed))
            case .math(let formula):
                if let rendered = LaTeXMathRenderer.render(formula, fontSize: fontSize, scale: displayScale) {
                    let description = LaTeXMath.spokenDescription(for: formula.latex)
                    spoken.append(description)
                    let image = Image(rendered.cgImage, scale: rendered.scale, label: Text(verbatim: description))
                        .renderingMode(.template)
                    append(Text(image).baselineOffset(-rendered.baselineFromBottom))
                } else {
                    spoken.append(formula.raw)
                    append(Text(verbatim: formula.raw))
                }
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

    private func highlightColor(covering range: Range<Int>) -> Color? {
        if highlights.contains(where: { $0.isCurrent && $0.range.overlaps(range) }) {
            return style.currentHighlightColor
        }
        if highlights.contains(where: { !$0.isCurrent && $0.range.overlaps(range) }) {
            return style.highlightColor
        }
        return nil
    }

    static func spokenPlainText(for text: String) -> String {
        LaTeXMath.parse(text).map { segment in
            switch segment {
            case .text(let chunk):
                return String(MarkdownMathInline.plain(chunk).characters)
            case .math(let formula):
                return LaTeXMathRenderer.canRender(formula) ? LaTeXMath.spokenDescription(for: formula.latex) : formula.raw
            }
        }.joined()
    }
}

// MARK: - Markdown em linha e realces nos trechos de texto ao redor das fórmulas

private enum MarkdownMathInline {
    private static let options = AttributedString.MarkdownParsingOptions(
        allowsExtendedAttributes: false,
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible)

    static func plain(_ source: String) -> AttributedString {
        (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    }

    static func plainLength(of source: String) -> Int {
        marked(source).text.characters.count
    }

    static func attributed(
        _ source: String,
        style: StretchMarkdownStyle,
        highlights: [ReadingHighlight],
        baseOffset: Int
    ) -> AttributedString {
        guard style.markColor != nil || !highlights.isEmpty else { return plain(source) }
        let resultMark = marked(source)
        var attributed = resultMark.text
        var position: (_ offset: Int, _ isEnd: Bool) -> Int = { offset, _ in offset }
        if let markColor = style.markColor {
            paint(resultMark.marks, with: markColor, in: &attributed)
        } else if !resultMark.delimiters.isEmpty {
            attributed = plain(source)
            position = { offset, isEnd in
                let skipped = 2 * resultMark.delimiters.count(where: { isEnd ? $0 < offset : $0 <= offset })
                let (sum, overflow) = offset.addingReportingOverflow(skipped)
                return overflow ? Int.max : sum
            }
        }
        let localLength = resultMark.text.characters.count
        let localSpan = baseOffset..<(baseOffset + localLength)
        for isCurrent in [false, true] {
            let ranges = highlights.compactMap { mark -> Range<Int>? in
                guard mark.isCurrent == isCurrent, mark.range.overlaps(localSpan) else { return nil }
                let clamped = mark.range.clamped(to: localSpan)
                let lower = position(clamped.lowerBound - baseOffset, false)
                let upper = position(clamped.upperBound - baseOffset, true)
                return lower < upper ? lower..<upper : nil
            }
            paint(ranges, with: isCurrent ? style.currentHighlightColor : style.highlightColor, in: &attributed)
        }
        return attributed
    }

    private struct MarkedText {
        let text: AttributedString
        let marks: [Range<Int>]
        let delimiters: [Int]
    }

    private static func marked(_ source: String) -> MarkedText {
        let parsed = plain(source)
        guard String(parsed.characters).contains("==") else {
            return MarkedText(text: parsed, marks: [], delimiters: [])
        }
        let chars = Array(parsed.characters)
        var isCode: [Bool] = []
        isCode.reserveCapacity(chars.count)
        for run in parsed.runs {
            let flag = run.inlinePresentationIntent?.contains(.code) == true
            isCode.append(contentsOf: repeatElement(flag, count: parsed.characters[run.range].count))
        }
        let starts = markPairs(in: chars, isCode: isCode).flatMap { [$0.open, $0.close] }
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

    private static func markPairs(in chars: [Character], isCode: [Bool]) -> [(open: Int, close: Int)] {
        var pairs: [(open: Int, close: Int)] = []
        var open: Int?
        var lineHasText = false
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if ch == "=", !isCode[index] {
                var end = index
                while end < chars.count, chars[end] == "=", !isCode[end] { end += 1 }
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
