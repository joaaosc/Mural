import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI

/// Prepara a nota longa antes de montar a rolagem, para não restaurar a posição na altura de um indicador de espera.
nonisolated struct PreparedNote: Sendable {
    struct Key: Equatable, Sendable {
        let id: UUID
        let text: String?
        let record: KeySentenceRecord?
        let folds: Bool

        init(_ item: BoardItem, folds: Bool) {
            id = item.id
            text = item.text
            record = item.keySentences
            self.folds = folds
        }
    }

    let key: Key
    let result: FoldResult?
    let rows: MarkdownRows?

    @concurrent
    static func load(_ item: BoardItem, folds: Bool) async throws -> Self {
        try Task.checkCancellation()
        let result = NoteFolding.fold(for: item, folds: folds)
        try Task.checkCancellation()
        let rows = result.flatMap(MarkdownRows.init)
        try Task.checkCancellation()
        let key = Key(item, folds: folds)
        return Self(key: key, result: result, rows: rows)
    }
}

/// Título e corpo da nota na página de leitura, com o corpo em Markdown dobrado.
///
/// Fica numa view própria para que a dobra só seja refeita quando o cartão
/// muda, e não a cada passo da rolagem da página.
struct NotePageContent: View {
    let item: BoardItem
    let model: BoardModel?
    let session: BoardWindowSession?
    var prepared: PreparedNote?

    @Environment(\.detailTextScale) private var textScale
    @Environment(\.readingComfort) private var comfort
    /// O ajuste global da dobra; a nota pode ter a escolha dela (`BoardWindowSession.foldOverrides`).
    @Environment(\.foldsNoteParagraphs) private var foldsByDefault
    /// As ferramentas de leitura da janela: o painel mostra o sumário e a busca desta nota enquanto a página está aberta.
    @Environment(ReadingTools.self) private var reading: ReadingTools?
    /// A identidade desta página perante as ferramentas de leitura (`attachNote`/`detachNote`).
    @State private var owner = PageOwner()

    var body: some View {
        let folds = prepared?.key.folds ?? session?.foldOverrides[item.id] ?? foldsByDefault
        let result = prepared == nil ? NoteFolding.fold(for: item, folds: folds) : prepared?.result
        let rows = prepared == nil ? result.flatMap(MarkdownRows.init) : prepared?.rows
        VStack(alignment: .leading, spacing: 18 * textScale) {
            HStack(alignment: .firstTextBaseline) {
                // Na leitura, o corpo inteiro mantém as posições da busca e das tarefas.
                if result == nil || item.bodyAfterMatchingTitle == nil {
                    Text(item.title)
                        .detailFont(.largeTitle, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                        .textSelection(.enabled)
                }
                if let session, result != nil {
                    Spacer()
                    Button("Dobrar parágrafos", systemImage: folds ? "rectangle.compress.vertical" : "rectangle.expand.vertical") {
                        session.setFoldsParagraphs(!folds, for: item.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(folds ? "Mostrar o texto inteiro desta nota" : "Dobrar os parágrafos desta nota")
                    // O estado no RÓTULO: é onde o VoiceOver e o teste de interface o leem.
                    .accessibilityLabel(folds ? "Dobrar parágrafos: ligado" : "Dobrar parágrafos: desligado")
                    .accessibilityIdentifier("note-fold-toggle")
                }
            }
            if let result {
                FoldedTextView(itemID: item.id, result: result, session: session, note: reading?.note, rows: rows)
                    // Trocar a dobra com o mesmo texto remonta a view. Sem isso, o `replaceDocument` fecharia os abertos e
                    // gravaria a lista vazia por cima da memória dos parágrafos abertos.
                    .id(folds)
                    .stretchMarkdownStyle(.notePage(scale: textScale, design: comfort.fontDesign))
                    .lineSpacing(comfort.lineSpacing.noteSpacing * textScale)
                    .modifier(NoteTaskToggle(itemID: item.id, source: result.segmentation.source, session: session))
                    .stretchMarkdownImage {
                        NoteImageView(image: $0, item: item, model: model, maxPixelSize: 1600, session: session)
                    }
            }
        }
        // Na página e a cada texto novo da nota (uma tarefa marcada, uma edição): o painel acompanha.
        .onChange(of: result, initial: true) { _, new in
            guard let reading else { return }
            if let new {
                reading.attachNote(itemID: item.id, result: new, rows: rows, owner: owner)
            } else {
                reading.detachNote(owner: owner)
            }
        }
        .onDisappear { reading?.detachNote(owner: owner) }
    }

    /// Só serve de dono: as ferramentas de leitura comparam a identidade para a saída de uma nota antiga não apagar a nova.
    private final class PageOwner {}
}

/// Faz a tarefa da nota virar botão na página; sem sessão (prévias), ela fica só desenho.
private struct NoteTaskToggle: ViewModifier {
    let itemID: UUID
    let source: String
    let session: BoardWindowSession?

    func body(content: Content) -> some View {
        if let session {
            content.stretchMarkdownTaskToggle { segment in
                session.toggleNoteTask(itemID, segment: segment, source: source)
            }
        } else {
            content
        }
    }
}
