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
        guard result.segmentation.segments.count > 256 || result.segmentation.source.utf8.count > 65_536 else { return nil }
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

    func visibleRows(open: Set<StretchID>) -> [Row] {
        guard hasSplitFolds else { return rows }
        return rows.filter { row in
            guard let fold = row.splitFold, row.id.offset > 0 else { return true }
            return open.contains(fold)
        }
    }

    private static func canSplit(_ block: ReadingBlock) -> Bool {
        switch block.kind {
        case .codeBlock, .table: true
        case .paragraph, .blockQuote:
            // Uma marcação pode atravessar a quebra. Manter o bloco original nesse caso.
            !block.text.utf8.contains { "\\`*_~=[]<>&".utf8.contains($0) }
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

/// Só as linhas na vizinhança da janela instanciam as views do Markdown.
public struct LazyMarkdownView: View {
    let result: FoldResult
    let layout: MarkdownRows
    let state: Binding<StretchState>?
    let highlights: [Int: [ReadingHighlight]]
    let toggleTask: ((Int) -> Void)?
    @Environment(\.stretchMarkdownStyle) private var style

    public init(
        result: FoldResult, layout: MarkdownRows, state: Binding<StretchState>? = nil,
        highlights: [ReadingHighlight] = [], toggleTask: ((Int) -> Void)? = nil
    ) {
        self.result = result
        self.layout = layout
        self.state = state
        self.highlights = Dictionary(grouping: highlights, by: \.block)
        self.toggleTask = toggleTask
    }

    public var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(layout.visibleRows(open: state?.wrappedValue.openIDs ?? [])) { row in
                content(row)
                    .padding(.top, style.blockSpacing * row.spacing)
            }
        }
        .font(style.body)
    }

    @ViewBuilder
    private func content(_ row: MarkdownRows.Row) -> some View {
        if let literal = row.literal, row.splitFold.map({ state?.wrappedValue.isOpen($0) == true }) ?? true {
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
                if let fold = row.splitFold, let state {
                    Button {
                        state.wrappedValue.toggle(fold)
                    } label: {
                        text.multilineTextAlignment(.leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("stretch-\(fold)-\(row.id.offset)")
                } else {
                    text
                }
            }
        } else {
            let local = row.fold(in: result)
            let marks = row.highlights(in: highlights)
            let stretch = layout.index.stretch(ofBlock: row.id.block)
            Group {
                if let state {
                    let binding = row.binding(for: local, in: state, stretch: stretch)
                    let view = StretchMarkdownView(result: local, state: binding).stretchMarkdownHighlights(marks)
                    if let toggleTask, case .listItem(.task, _) = row.kind {
                        view.stretchMarkdownTaskToggle { toggleTask(row.id.block + $0) }
                            .accessibilityIdentifier("stretch-task-\(row.id.block)")
                    } else if let stretch {
                        view.accessibilityIdentifier("stretch-\(stretch)")
                    } else {
                        view
                    }
                } else {
                    StretchMarkdownView(result: local, state: StretchState(document: local.document))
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

    @MainActor
    func binding(for local: FoldResult, in state: Binding<StretchState>, stretch: StretchID?) -> Binding<StretchState> {
        let closed = StretchState(document: local.document)
        guard let stretch, let localID = local.document.stretchIDs.first else { return .constant(closed) }
        return Binding {
            var visible = closed
            if state.wrappedValue.isOpen(stretch) { visible.toggle(localID) }
            return visible
        } set: { new in
            if state.wrappedValue.isOpen(stretch) != new.isOpen(localID) { state.wrappedValue.toggle(stretch) }
        }
    }
}
