import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// Uma âncora da nota inteira, independente da numeração local de cada trecho desenhado.
public nonisolated struct MarkdownRowID: Hashable, Sendable {
    public let block: Int
    let offset: Int
}

public nonisolated struct MarkdownRows: Sendable {
    public let index: NoteReadingIndex
    let rows: [Row]
    let isLong: Bool
    private let hasSplitFolds: Bool

    struct Row: Identifiable, Sendable {
        let id: MarkdownRowID
        let spacing: Double
        var lastBlock: Int
        var literal: String?
        let kind: ReadingBlock.Kind
        var splitFold: StretchID?
        var continuation: String?
    }

    public init?(_ result: FoldResult) {
        isLong = result.segmentation.segments.count > 256 || result.segmentation.source.utf8.count > 65_536
        let hasMath = LaTeXMath.containsMath(in: result.segmentation.source)
        guard isLong || hasMath || result.decisions.contains(where: { if case .folded = $0 { true } else { false } }) else {
            return nil
        }
        let index = NoteReadingIndex(result: result)
        self.index = index
        var rows: [Row] = []
        var previousList = false
        for block in index.blocks {
            let list = result.segmentation.segments[block.id].kind == .listItem
            // Manter o contexto do primeiro recuo sem juntar uma lista inteira em uma linha.
            if case .listItem(nil, _) = block.kind, previousList, let previous = rows.last,
                previous.continuation == nil, previous.id.block == previous.lastBlock
            {
                rows[rows.count - 1].lastBlock = block.id
                continue
            }
            let spacing = rows.isEmpty ? 0.0 : (list && previousList ? 1.0 / 3 : 1)
            previousList = list
            var row = Row(id: MarkdownRowID(block: block.id, offset: 0), spacing: spacing, lastBlock: block.id, kind: block.kind)
            if case .listItem(nil, _) = block.kind { row.continuation = block.text }
            if block.text.utf8.count > 16_384, Self.canSplit(block) {
                Self.appendLines(block, first: row, to: &rows)
            } else {
                rows.append(row)
            }
        }
        self.rows = rows
        hasSplitFolds = rows.contains { $0.splitFold != nil }
    }

    func visibleRows(closed: Set<StretchID>) -> [Row] {
        guard hasSplitFolds, !closed.isEmpty else { return rows }
        return rows.filter { row in
            guard let fold = row.splitFold, row.id.offset > 0 else { return true }
            return !closed.contains(fold)
        }
    }

    private static func canSplit(_ block: ReadingBlock) -> Bool {
        switch block.kind {
        case .codeBlock, .table: true
        case .paragraph, .blockQuote:
            // Uma marcação (ou fórmula LaTeX) pode atravessar a quebra. Manter o bloco original nesse caso.
            !block.text.utf8.contains { "\\`*_~=[]<>&$".utf8.contains($0) }
        default: false
        }
    }

    /// Quebra só na apresentação. A busca continua contando caracteres no bloco inteiro.
    private static func appendLines(_ block: ReadingBlock, first: Row, to rows: inout [Row]) {
        let lines = block.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var position = 0
        for start in stride(from: 0, to: lines.count, by: 48) {
            let end = min(start + 48, lines.count)
            let part = String(block.text[lines[start].startIndex..<lines[end - 1].endIndex])
            let id = MarkdownRowID(block: block.id, offset: position)
            rows.append(
                Row(
                    id: id, spacing: start == 0 ? first.spacing : 0, lastBlock: block.id,
                    literal: part, kind: block.kind, splitFold: block.stretch))
            position += part.count + 1
        }
    }

    public func anchor(block: Int, offset: Int) -> MarkdownRowID? {
        rows.last { $0.id.block <= block && ($0.id.block < block || $0.id.offset <= offset) }?.id
    }
}

/// O leitor personaliza só os parágrafos dobráveis. As notas longas continuam montando apenas as linhas próximas.
public struct MarkdownRowsView<Paragraph: View>: View {
    let result: FoldResult
    let layout: MarkdownRows
    let closed: Set<StretchID>
    let highlights: [Int: [ReadingHighlight]]
    let toggleTask: ((Int) -> Void)?
    let paragraph: (StretchID, MarkdownRowView) -> Paragraph
    @Environment(\.stretchMarkdownStyle) private var style

    public init(
        result: FoldResult, layout: MarkdownRows, closed: Set<StretchID> = [],
        highlights: [ReadingHighlight] = [], toggleTask: ((Int) -> Void)? = nil,
        @ViewBuilder paragraph: @escaping (StretchID, MarkdownRowView) -> Paragraph = { _, row in row }
    ) {
        self.result = result
        self.layout = layout
        self.closed = closed
        self.highlights = Dictionary(grouping: highlights, by: \.block)
        self.toggleTask = toggleTask
        self.paragraph = paragraph
    }

    public var body: some View {
        Group {
            if layout.isLong {
                LazyVStack(alignment: .leading, spacing: 0) { rows }
            } else {
                VStack(alignment: .leading, spacing: 0) { rows }
            }
        }
        .font(style.body)
    }

    private var rows: some View {
        ForEach(layout.visibleRows(closed: closed)) { row in
            let stretch = layout.index.stretch(ofBlock: row.id.block)
            let view = MarkdownRowView(
                row: row, result: result, isOpen: stretch.map { !closed.contains($0) } ?? true,
                highlights: highlights, toggleTask: toggleTask)
            Group {
                if let stretch {
                    paragraph(stretch, view)
                } else {
                    view
                }
            }
            .padding(.top, style.blockSpacing * row.spacing)
        }
    }
}

public struct MarkdownRowView: View {
    let row: MarkdownRows.Row
    let result: FoldResult
    public let isOpen: Bool
    let highlights: [Int: [ReadingHighlight]]
    let toggleTask: ((Int) -> Void)?
    @Environment(\.stretchMarkdownStyle) private var style

    public var offset: Int { row.id.offset }

    public var body: some View {
        if let literal = row.literal, isOpen {
            let text = literalText(literal, id: row.id).frame(maxWidth: .infinity, alignment: .leading)
            switch row.kind {
            case .codeBlock, .table:
                text.font(style.code)
                    .padding(.horizontal, style.indent / 2)
                    .background(.quaternary.opacity(0.5))
            case .blockQuote:
                text.foregroundStyle(.secondary)
                    .padding(.leading, style.indent * 0.75)
                    .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: max(2, style.indent / 6)) }
            default:
                text
            }
        } else {
            let local = row.fold(in: result)
            let marks = row.highlights(in: highlights)
            let localState = row.state(for: local, isOpen: isOpen)
            Group {
                if LaTeXMath.containsMath(in: local.segmentation.source) {
                    MarkdownMathView(
                        result: local,
                        state: localState,
                        highlights: marks,
                        toggleTask: toggleTask,
                        blockOffset: row.id.block)
                } else if let toggleTask, case .listItem(.task, _) = row.kind {
                    StretchMarkdownView(result: local, state: .constant(StretchState(document: local.document)))
                        .stretchMarkdownTaskToggle { toggleTask(row.id.block + $0) }
                        .accessibilityIdentifier("stretch-task-\(row.id.block)")
                        .stretchMarkdownHighlights(marks)
                } else {
                    StretchMarkdownView(result: local, state: localState)
                        .stretchMarkdownHighlights(marks)
                }
            }
            .padding(.leading, row.leadingIndent * style.indent)
        }
    }

    private func literalText(_ text: String, id: MarkdownRowID) -> Text {
        guard let marks = highlights[id.block] else { return Text(verbatim: text) }
        var attributed = AttributedString(text)
        let range = id.offset..<(id.offset + text.count)
        for mark in marks where mark.range.overlaps(range) {
            let visible = mark.range.clamped(to: range)
            let start = attributed.characters.index(attributed.startIndex, offsetBy: visible.lowerBound - id.offset)
            let end = attributed.characters.index(start, offsetBy: visible.count)
            attributed[start..<end].backgroundColor = mark.isCurrent ? style.currentHighlightColor : style.highlightColor
        }
        return Text(attributed)
    }
}

extension MarkdownRows.Row {
    var leadingIndent: Double {
        guard continuation != nil, case .listItem(nil, let depth) = kind else { return 0 }
        return Double(depth) + 4.0 / 3
    }

    func fold(in result: FoldResult) -> FoldResult {
        if let continuation { return NoteFolding.unfolded(continuation) }
        if result.segmentation.segments.count == 1 { return result }
        let first = id.block
        let segments = result.segmentation.segments
        let text = first == lastBlock ? segments[first].text : segments[first...lastBlock].map(\.text).joined()
        guard case .folded(_, _, let choice) = result.decisions[first] else { return NoteFolding.unfolded(text) }
        let local = SentenceChoice(sentenceID: SentenceID(segment: 0, index: choice.sentenceID.index), source: choice.source)
        let segmentation = TextSegmenter.segment(text)
        return (try? StretchFolder.fold(segmentation, choices: [0: local])) ?? StretchFolder.foldWithFirstSentence(segmentation)
    }

    func highlights(in marks: [Int: [ReadingHighlight]]) -> [ReadingHighlight] {
        guard !marks.isEmpty else { return [] }
        return (id.block...lastBlock).flatMap { block in
            (marks[block] ?? []).map { ReadingHighlight(block: block - id.block, range: $0.range, isCurrent: $0.isCurrent) }
        }
    }

    func state(for local: FoldResult, isOpen: Bool) -> StretchState {
        var state = StretchState(document: local.document)
        if isOpen, let id = local.document.stretchIDs.first { state.toggle(id) }
        return state
    }
}
